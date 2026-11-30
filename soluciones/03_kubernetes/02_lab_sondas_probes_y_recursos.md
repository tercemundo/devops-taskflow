# Solución — `02_lab_sondas_probes_y_recursos.sh`

**Script generador:** `scripts/03_kubernetes/02_lab_sondas_probes_y_recursos.sh`
**Escenario creado en:** `/tmp/lab-k8s-probes`
**Tema:** diferencias prácticas entre `startupProbe`, `readinessProbe` y `livenessProbe`.

**Requisitos:** cluster + `kubectl` conectado.

---

## 1. Generar el escenario

```bash
bash scripts/03_kubernetes/02_lab_sondas_probes_y_recursos.sh
cd /tmp/lab-k8s-probes
```

### Qué hace la app (para entender las 3 sondas)

| Endpoint | Condición | Sonda que lo usa | Efecto del fallo |
|---|---|---|---|
| `GET :8000/health/startup` | `503` durante los **primeros 15 s**, después `200` | `startupProbe` | Retrasa las otras sondas; si falla muchas veces ⇒ **CrashLoopBackOff** |
| `GET :8000/health/ready` | `503` si existe `/tmp/unhealthy` | `readinessProbe` | El Pod **sale del Service** (sin reiniciarse) |
| `GET :8000/health/live` | `500` si existe `/tmp/deadlock` | `livenessProbe` | Kubernetes **reinicia el contenedor** |

Sondas del YAML:

```yaml
startupProbe:
  httpGet: { path: /health/startup, port: 8000 }
  failureThreshold: 10     # 10 intentos
  periodSeconds: 3         # × 3 s = 30 s máximos de tolerancia
# readinessProbe y livenessProbe: periodSeconds: 5 (sin failureThreshold explícito => default 3)
```

---

## 2. Paso 1 — aplicar

```bash
kubectl apply -f app-con-sondas.yaml
kubectl -n taskflow-probes get all
```

---

## 3. Paso 2 — observar el arranque lento (startupProbe)

```bash
kubectl -n taskflow-probes get pods -w
```

```
NAME                               READY   STATUS    RESTARTS   AGE
api-health-demo-7d9f4c5b88-2xk9p   0/1     Running   0          3s     ← aún no READY (dura ~15 s)
api-health-demo-7d9f4c5b88-2xk9p   1/1     Running   0          17s    ← pasó a READY
```

Ctrl+C y comprobá:

```bash
kubectl -n taskflow-probes get pods
kubectl -n taskflow-probes describe pod api-health-demo-7d9f4c5b88-xxxxx | sed -n '/Conditions\|Events/,$p'
```

**Qué NO debe pasar:** que el contenedor se reinicie durante esos 15 s. Eso es
justamente lo que evita el `startupProbe`: **sin él**, el `livenessProbe` (que falla
las primeras ~3 veces) reiniciaría el Pod antes de terminar de arrancar.

Verificalo:

```bash
kubectl -n taskflow-probes get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.containerStatuses[0].restartCount}{"\n"}{end}'
# → restartCount 0  (en todos)
```

**Prueba opcional (importante):** quitá el `startupProbe` y observá el efecto.

```bash
kubectl -n taskflow-probes get deploy api-health-demo -o yaml | grep -A3 startupProbe
# Editá y borrá el bloque startupProbe:
kubectl -n taskflow-probes edit deploy api-health-demo
# Esperá el nuevo rollout:
kubectl -n taskflow-probes get pods -w   # → verás RESTARTS subir / CrashLoopBackOff
```

---

## 4. Paso 3 — Readiness: sacar un Pod del Service SIN reiniciarlo

```bash
POD1=$(kubectl -n taskflow-probes get pods -l app=api-health-demo -o jsonpath='{.items[0].metadata.name}')
echo "Pod afectado: $POD1"

kubectl -n taskflow-probes get endpoints api-health-svc
# → 2 IPs
```

Simular fallo de dependencia:

```bash
kubectl -n taskflow-probes exec $POD1 -- touch /tmp/unhealthy
```

Observar en caliente (otra terminal):

```bash
kubectl -n taskflow-probes get pods -w
```

```
READY 0/1     ← pasó de 1/1 a 0/1, STATUS sigue Running, RESTARTS sigue 0
```

Endpoints:

```bash
kubectl -n taskflow-probes get endpoints api-health-svc
# → sólo 1 IP (la del otro Pod); la del Pod roto desapareció
```

Y lo crucial — **no reinició**:

```bash
kubectl -n taskflow-probes get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.containerStatuses[0].restartCount}{"\n"}{end}'
# → ambos en 0
kubectl -n taskflow-probes describe pod $POD1 | grep -A2 'Readiness'
# → Readiness probe failed: HTTP probe failed with statuscode: 503
```

Comprobar que el tráfico va sólo al sano:

```bash
kubectl -n taskflow-probes run probe --rm -it --restart=Never --image=curlimages/curl:8.7.1 -- \
  sh -c 'for i in $(seq 1 6); do curl -s -o /dev/null -w "%{http_code}\n" http://api-health-svc/; done'
```

Recuperar:

```bash
kubectl -n taskflow-probes exec $POD1 -- rm -f /tmp/unhealthy
sleep 6                       # periodSeconds: 5
kubectl -n taskflow-probes get pods        # vuelve a 1/1
kubectl -n taskflow-probes get endpoints api-health-svc   # 2 IPs otra vez
```

---

## 5. Paso 4 — Liveness: reiniciar el Pod por deadlock

```bash
POD2=$(kubectl -n taskflow-probes get pods -l app=api-health-demo -o jsonpath='{.items[1].metadata.name}')
echo "Pod a bloquear: $POD2"

kubectl -n taskflow-probes exec $POD2 -- touch /tmp/deadlock
```

Observar:

```bash
kubectl -n taskflow-probes get pods -w
```

```
READY 1/1  RESTARTS 0   ← primer fallo
READY 1/1  RESTARTS 1   ← tras 3 fallos × 5 s ≈ 15 s, K8s reinicia el contenedor
```

Comprobación definitiva:

```bash
kubectl -n taskflow-probes get pods
# → RESTARTS = 1 (en el Pod que tocamos)

kubectl -n taskflow-probes describe pod $POD2 | sed -n '/Events/,$p'
#   Liveness probe failed: HTTP probe failed with statuscode: 500
#   Container ... failed liveness probe, will be restarted

# El containerID cambió (contenedor NUEVO, mismo Pod):
kubectl -n taskflow-probes get pod $POD2 -o jsonpath='{.status.containerStatuses[0].containerID}'; echo

# Logs del contenedor ANTES del reinicio:
kubectl -n taskflow-probes logs $POD2 --previous | tail
```

**Por qué se "cura":** `/tmp/deadlock` vive en el filesystem del **contenedor**; al
reiniciarse, el archivo desaparece y la sonda vuelve a `200`.

---

## 6. Tabla resumen (la respuesta a la consigna)

| | `startupProbe` | `readinessProbe` | `livenessProbe` |
|---|---|---|---|
| **Pregunta** | ¿Ya terminó de arrancar? | ¿Puedo recibir tráfico ahora? | ¿Está vivo o colgó? |
| **Ante el fallo** | Espera (bloquea a las otras) | **Saca del Service** | **Reinicia el contenedor** |
| **Corre mientras** | Hasta `failureThreshold × periodSeconds` | Toda la vida del Pod | Toda la vida del Pod |
| **Default** | `initialDelay=0` | `initialDelay=0` | `initialDelay=0` |
| **Casos de uso** | Arranque > 30 s, cargas pesadas | Warmup, dependencia caída, drain | Deadlock, memory leak, GC colgado |
| **Demo del lab** | 15 s de `503` en `/health/startup` | `/tmp/unhealthy` | `/tmp/deadlock` |

Regla práctica:

> Si **reiniciar** ayuda → `liveness`.
> Si **reiniciar no arregla nada** pero no debe recibir tráfico → `readiness`.
> Si el proceso es lento en arrancar → `startupProbe` (y usá `liveness` acorde).

---

## 7. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `CrashLoopBackOff` apenas arranca | `livenessProbe` demasiado agresivo sin `startupProbe` | Sumá `startupProbe` o subí `initialDelaySeconds`/`failureThreshold` |
| El Pod sale del Service pero igual "está vivo" | Fallo de `readiness` (comportamiento correcto) | Es lo esperado; revisá la dependencia que falló |
| Los endpoints no cambian | Esperaste menos de `periodSeconds` | Esperá 5 s o mirá `describe` (eventos de probe) |
| `exec` falla con `file not found` | El `touch` usa distinto Pod/namespace | Verificá `$POD1` y `-n taskflow-probes` |
| El `--previous` no encuentra logs | No hubo reinicio | Verificá `RESTARTS` |

---

## 8. Limpieza

```bash
kubectl delete ns taskflow-probes --wait=false
cd /
rm -rf /tmp/lab-k8s-probes
```
