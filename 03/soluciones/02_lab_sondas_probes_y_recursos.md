# Solución — `02_lab_sondas_probes_y_recursos.sh`

**Script generador:** `03/scripts/02_lab_sondas_probes_y_recursos.sh`
**Escenario creado en:** `/tmp/lab-k8s-probes`
**Tema:** diferencias prácticas entre `startupProbe`, `readinessProbe` y `livenessProbe`.

**Requisitos:** cluster + `kubectl` conectado.

---

## 1. Generar el escenario

```bash
bash 03/scripts/02_lab_sondas_probes_y_recursos.sh
cd /tmp/lab-k8s-probes
```

### Qué hace la app (para entender las 3 sondas)

| Endpoint | Condición | Sonda que lo usa | Efecto del fallo |
|---|---|---|---|
| `GET :8000/health/startup` | `503` durante los **primeros 15 s**, después `200` | `startupProbe` | Retrasa las otras sondas; si agota todos los intentos ⇒ **reinicia el contenedor** |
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

Verificá que el arranque lento no produzca reinicios:

```bash
kubectl -n taskflow-probes get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.containerStatuses[0].restartCount}{"\n"}{end}'
# → restartCount 0  (en todos)
```

**Prueba opcional:** si quitás `startupProbe`, en **esta app** los Pods pueden pasar a
Ready casi inmediatamente, porque `/health/live` ya devuelve `200` durante el arranque.
No corresponde esperar un CrashLoopBackOff: el `503` inicial sólo existe en
`/health/startup`. En una aplicación real cuyo `livenessProbe` falle durante el arranque,
quitar la sonda de startup sí podría provocar reinicios.

Si agota todos sus intentos, `startupProbe` también hace que kubelet reinicie el
contenedor; hasta entonces impide que se ejecuten las sondas de readiness y liveness.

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

La comprobación válida es que la IP del Pod pase de `addresses` a
`notReadyAddresses` (o que su endpoint tenga `conditions.ready=false` en EndpointSlice).
Pedir `/` con curl no distinguiría los backends: este handler devuelve `200` en esa ruta
tanto en el Pod sano como en el que falla readiness.

```bash
kubectl -n taskflow-probes get endpoints api-health-svc -o yaml
kubectl -n taskflow-probes get endpointslice -l kubernetes.io/service-name=api-health-svc
```

Recuperar (esperando la condición, no una cantidad fija de segundos):

```bash
kubectl -n taskflow-probes exec $POD1 -- rm -f /tmp/unhealthy
kubectl -n taskflow-probes wait --for=condition=Ready pod/$POD1 --timeout=60s
kubectl -n taskflow-probes get pods        # vuelve a 1/1
kubectl -n taskflow-probes get endpoints api-health-svc   # 2 IPs otra vez
```

La propagación al objeto Endpoints/EndpointSlice es asíncrona: si todavía no aparecen
las 2 IPs, hay que reintentar con un timeout en lugar de asumir que siempre tarda 5 s.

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
reiniciarse, el archivo desaparece y la sonda vuelve a `200`. El servidor habilita
`allow_reuse_address` para poder volver a bindear el puerto 8000 en la misma red del Pod
sin caer en `Address already in use` por conexiones TCP del proceso anterior.

---

## 6. Tabla resumen (la respuesta a la consigna)

| | `startupProbe` | `readinessProbe` | `livenessProbe` |
|---|---|---|---|
| **Pregunta** | ¿Ya terminó de arrancar? | ¿Puedo recibir tráfico ahora? | ¿Está vivo o colgó? |
| **Ante el fallo** | Bloquea las otras; al agotar intentos reinicia | **Saca del Service** | **Reinicia el contenedor** |
| **Corre mientras** | Hasta el primer éxito o agotar los intentos | Toda la vida del Pod | Toda la vida del Pod |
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
| Los endpoints no cambian | Sonda y propagación asíncronas | Reintentá con timeout y mirá `describe` (eventos de probe) |
| `exec` falla con `file not found` | El `touch` usa distinto Pod/namespace | Verificá `$POD1` y `-n taskflow-probes` |
| El `--previous` no encuentra logs | No hubo reinicio | Verificá `RESTARTS` |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/02_lab_sondas_probes_y_recursos.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 02_lab_sondas_probes_y_recursos
```

## 8. Limpieza

Desde la raíz del repositorio:

```bash
bash 03/cleanup/02_lab_sondas_probes_y_recursos.cleanup.sh
```

El cleanup es idempotente y borra únicamente `taskflow-probes` y
`/tmp/lab-k8s-probes`.
