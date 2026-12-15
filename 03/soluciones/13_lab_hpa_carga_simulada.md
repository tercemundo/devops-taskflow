# Solución — `14_lab_hpa_carga_simulada.sh`

**Script generador:** `03/scripts/14_lab_hpa_carga_simulada.sh`  
**Escenario creado en:** `/tmp/lab-k8s-hpa`  
**Tema:** HPA `autoscaling/v2`, metrics-server y escalamiento por carga simulada
con un Pod de BusyBox (desafío 01 del capítulo).

**Requisitos:** `kubectl`, un clúster accesible y **metrics-server** instalado
(sin él el HPA no puede leer CPU y se queda en `<unknown>`).

```bash
kubectl version --client
kubectl cluster-info
kubectl top nodes          # tiene que devolver métricas
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/14_lab_hpa_carga_simulada.sh
cd /tmp/lab-k8s-hpa
ls
# deployment.yaml  hpa.yaml  ns.yaml  service.yaml
```

- `deployment.yaml`: Deployment `hpa-web`, 1 réplica de `registry.k8s.io/hpa-example`
  (la app clásica de demo del HPA: responde páginas de phpinfo y consume CPU
  cuando le llegan requests), con `requests.cpu: 100m`.
- `service.yaml`: Service `hpa-web-svc` (ClusterIP :80).
- `hpa.yaml`: HPA `autoscaling/v2`, `minReplicas: 1`, `maxReplicas: 5`,
  target de **50 % de CPU** (utilización media sobre el `request`).

---

## 2. Desplegar y crear el HPA

```bash
kubectl apply -f ns.yaml -f deployment.yaml -f service.yaml
kubectl -n taskflow-hpa rollout status deployment/hpa-web --timeout=300s
kubectl apply -f hpa.yaml
kubectl -n taskflow-hpa get hpa
```

```
NAME      REFERENCE                TARGETS   MINPODS   MAXPODS   REPLICAS
hpa-web   Deployment/hpa-web       1%/50%    1         5         1
```

`TARGETS` aparece en `<unknown>` hasta que metrics-server entrega la primera
medición (unos 15–30 s):

```bash
kubectl -n taskflow-hpa get hpa hpa-web \
  -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}{"%"}{"\n"}'
```

En `autoscaling/v2` la CPU actual vive en `status.currentMetrics`
(`currentCPU` es de la API v1 y ya no aparece).

---

## 3. Carga simulada con BusyBox

En una terminal (se corta con `Ctrl+C`):

```bash
kubectl -n taskflow-hpa run carga --rm -it --restart=Never --image=busybox:1.36 -- \
  sh -c 'while true; do wget -q -O- http://hpa-web-svc; done'
```

O en segundo plano (como hace la respuesta automática), con tiempo acotado:

```bash
kubectl -n taskflow-hpa run carga --image=busybox:1.36 --restart=Never -- \
  sh -c "end=\$(( \$(date +%s) + 90 )); while [ \$(date +%s) -lt \$end ]; do \
  wget -q -O- http://hpa-web-svc >/dev/null 2>&1 || true; done; echo 'carga terminada'"
```

> Ojo con el shell del contenedor: BusyBox `sh` no tiene la variable `SECONDS`
> de bash. Usá `date +%s` para medir duración.

---

## 4. Observar el escalamiento

```bash
kubectl -n taskflow-hpa get hpa -w
kubectl -n taskflow-hpa get pod -w
```

Con la carga, la CPU sube por encima del 50 % del `request` (100 m → objetivo
50 m); el HPA recalcula cada ~15 s y pide más réplicas:

```
TARGETS   REPLICAS
138%/50%  5
```

Al terminar la carga, el HPA baja de vuelta a `minReplicas`, pero con el
**período de estabilización de scale-down** por defecto de 5 minutos
(`--horizontal-pod-autoscaler-downscale-stabilization-window`): no baja en el
instante.

---

## 5. Cómo se calcula

- Utilización = `CPU media observada / request del contenedor`.
- Con `request: 100m` y target 50 %, el HPA apunta a **50 m** de CPU media.
- `minReplicas`/`maxReplicas` acotan el resultado; nunca sale de ese rango.
- Si `TARGETS` queda en `<unknown>`: metrics-server no está instalado o el Pod
  no tiene `resources.requests` (sin request no hay porcentaje).

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| `kubectl top nodes` | devuelve métricas |
| `kubectl get hpa` | `TARGETS` deja de ser `<unknown>` |
| durante la carga | `desiredReplicas >= 2` (hasta 5 con carga sostenida) |
| `rollout status` | el Deployment pone las nuevas réplicas `Ready` |
| después de la carga | vuelve a 1 tras el cooldown de 5 min |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 14_lab_hpa_carga_simulada
```

## Limpieza

```bash
bash 03/cleanup/14_lab_hpa_carga_simulada.cleanup.sh
```

El cleanup muestra los objetos que va a borrar, elimina el namespace
`taskflow-hpa` (HPA, Deployment, Service y Pods incluidos) y
`/tmp/lab-k8s-hpa`. No toca otros namespaces ni archivos del curso. Para
limpiar todo el bloque nuevo de una vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
