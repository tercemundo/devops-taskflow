# Solución — `06_lab_requests_limits_y_qos.sh`

**Script generador:** `03/scripts/06_lab_requests_limits_y_qos.sh`  
**Escenario creado en:** `/tmp/lab-k8s-limits`  
**Namespace:** `taskflow-limits`  
**Tema:** `requests`, `limits`, clases QoS, CPU throttling y terminación por memoria (`OOMKilled`).

**Requisitos:** clúster (`minikube`, `kind`, `k3s`...) y `kubectl` conectado.

---

## 1. Generar el escenario

```bash
bash 03/scripts/06_lab_requests_limits_y_qos.sh
cd /tmp/lab-k8s-limits
ls     # qos-pods.yaml  oom-demo.yaml
```

El generador sólo crea esos manifiestos en `/tmp`; todavía no modifica el clúster.

Los tres Pods de QoS usan `busybox:1.36`, duermen una hora y tienen
`restartPolicy: Never`. El Pod `oom-demo` usa `python:3.12-slim`, tiene un límite
de memoria de `64Mi` y agrega bloques de 4 MiB a una lista hasta agotar ese límite.

---

## 2. Aplicar y esperar los tres Pods de QoS

```bash
kubectl create ns taskflow-limits
kubectl apply -f qos-pods.yaml

for pod in qos-guaranteed qos-burstable qos-besteffort; do
  kubectl -n taskflow-limits wait --for=condition=Ready \
    pod/$pod --timeout=240s
done

kubectl -n taskflow-limits get pods \
  qos-guaranteed qos-burstable qos-besteffort -o wide
```

Los tres deben llegar a `READY 1/1` y `STATUS Running`. La clase QoS se calcula a
partir de los recursos declarados; no se escribe manualmente en el manifiesto.

---

## 3. Verificar requests, limits y clase exacta

Una vista compacta de cada Pod:

```bash
for pod in qos-guaranteed qos-burstable qos-besteffort; do
  kubectl -n taskflow-limits get pod $pod \
    -o jsonpath='{.metadata.name}{"  QoS="}{.status.qosClass}{"\n"}{"  requests: cpu="}{.spec.containers[0].resources.requests.cpu}{" memory="}{.spec.containers[0].resources.requests.memory}{"\n"}{"  limits:   cpu="}{.spec.containers[0].resources.limits.cpu}{" memory="}{.spec.containers[0].resources.limits.memory}{"\n\n"}'
done
```

Resultado esperado:

| Pod | CPU requests / limits | Memoria requests / limits | QoS |
|---|---:|---:|---|
| `qos-guaranteed` | `100m` / `100m` | `64Mi` / `64Mi` | `Guaranteed` |
| `qos-burstable` | `50m` / `100m` | `32Mi` / `64Mi` | `Burstable` |
| `qos-besteffort` | sin definir / sin definir | sin definir / sin definir | `BestEffort` |

También se puede consultar directamente:

```bash
kubectl -n taskflow-limits get pod qos-guaranteed \
  -o jsonpath='{.status.qosClass}{"\n"}'       # Guaranteed
kubectl -n taskflow-limits get pod qos-burstable \
  -o jsonpath='{.status.qosClass}{"\n"}'       # Burstable
kubectl -n taskflow-limits get pod qos-besteffort \
  -o jsonpath='{.status.qosClass}{"\n"}'       # BestEffort
```

Para `Guaranteed`, **cada contenedor** debe tener requests y limits de CPU y de
memoria, con valores iguales para cada recurso. Para `BestEffort`, ningún
contenedor puede declarar requests ni limits. `Burstable` cubre los demás casos:
hay al menos un request o limit, pero la configuración no cumple todos los
requisitos de `Guaranteed`.

---

## 4. Provocar y comprobar `OOMKilled`

Aplicar el consumidor de memoria:

```bash
kubectl apply -f oom-demo.yaml
kubectl -n taskflow-limits get pod oom-demo -w
```

Primero puede aparecer `ContainerCreating` mientras se descarga la imagen. Después
el proceso consume memoria hasta que el cgroup alcanza `64Mi`. Cuando el Pod quede
terminado, presionar Ctrl+C y leer el estado estructurado:

```bash
kubectl -n taskflow-limits get pod oom-demo \
  -o jsonpath='reason={.status.containerStatuses[0].state.terminated.reason}{"\n"}exitCode={.status.containerStatuses[0].state.terminated.exitCode}{"\n"}restarts={.status.containerStatuses[0].restartCount}{"\n"}phase={.status.phase}{"\n"}restartPolicy={.spec.restartPolicy}{"\n"}'
```

Debe mostrar:

```text
reason=OOMKilled
exitCode=137
restarts=0
phase=Failed
restartPolicy=Never
```

El evento y el estado del contenedor también se ven con:

```bash
kubectl -n taskflow-limits describe pod oom-demo
```

`137 = 128 + 9`: es la convención para un proceso terminado por `SIGKILL` (señal 9).
Con `restartPolicy: Never`, kubelet registra la terminación pero **no vuelve a
iniciar el contenedor**. Por eso no hay `CrashLoopBackOff` ni incrementos de
`restartCount`: el experimento ocurre una sola vez.

> La columna `STATUS` de una salida tabular puede variar según la versión de
> Kubernetes. La verificación determinista es `state.terminated.reason=OOMKilled`,
> `exitCode=137`, `restartCount=0` y `phase=Failed`.

---

## 5. Qué significan requests y limits

| Campo | Función principal |
|---|---|
| `requests.cpu` | Cantidad usada por el scheduler para decidir si el Pod cabe en un nodo; también influye en el reparto relativo de CPU bajo contención |
| `requests.memory` | Cantidad de memoria considerada por el scheduler y relevante al evaluar presión/reclaim |
| `limits.cpu` | Cuota máxima de CPU que el contenedor puede consumir en cada período de control |
| `limits.memory` | Máximo de memoria utilizable por el cgroup del contenedor |

Un request **no es una partición exclusiva** del nodo ni un límite de uso. Un limit
tampoco cambia la cantidad que el scheduler reservó: esa decisión se basa en requests.

---

## 6. CPU throttling vs memoria OOM

### CPU: recurso compresible

Si un proceso intenta usar más CPU que su límite, no necesita ser eliminado. El
kernel retrasa su ejecución durante el resto del período de la cuota: eso es
**CPU throttling**. El contenedor sigue vivo, aunque su latencia puede aumentar.

### Memoria: no se “estrangula” como la CPU

La memoria ya asignada no puede comprimirse deteniendo temporalmente al proceso.
Cuando el cgroup alcanza su límite y no puede recuperar memoria suficiente, el OOM
killer del kernel termina un proceso. Kubernetes expone ese resultado como
`OOMKilled`; normalmente el código es `137`.

| Situación | Mecanismo | ¿Se reinicia aquí? |
|---|---|---|
| Uso de CPU por encima del límite | Throttling del cgroup | No |
| Uso de memoria hasta agotar el límite | OOM killer + `OOMKilled` | No, porque el Pod usa `restartPolicy: Never` |

Con otra política de reinicio, kubelet podría iniciar **un contenedor nuevo dentro
del mismo Pod**. Eso sería distinto de mover o recrear el Pod completo.

---

## 7. Para qué sirve QoS

Kubernetes usa la clase QoS como una de las señales para decisiones bajo presión de
recursos, especialmente en el orden de desalojo de Pods por presión en el nodo.
En términos generales, `Guaranteed` ofrece mayor protección que `Burstable`, y ésta
que `BestEffort`.

No es una garantía absoluta ni una prioridad de scheduler: también importan el uso
real respecto de los requests, el recurso que escasea y el estado del nodo. Tampoco
impide que un contenedor `Guaranteed` reciba OOM si alcanza su propio límite.

---

## 8. Respuesta ejecutable y verificaciones finales

Desde la raíz del repositorio:

```bash
bash 03/soluciones/06_lab_requests_limits_y_qos.answers.sh
```

Si faltan los YAML, la respuesta ejecuta el setup. Luego aplica los recursos,
espera los Pods QoS y el OOM, y comprueba todas las clases, requests, limits,
`reason`, `exitCode`, `restartCount`, fase final y política de reinicio.

---

## 9. Errores comunes

| Problema | Causa probable | Qué revisar |
|---|---|---|
| Un Pod QoS queda `Pending` | No alcanza CPU/memoria según requests | `kubectl -n taskflow-limits describe pod <pod>`, sección Events |
| La clase no es la esperada | Falta un request/limit o requests y limits difieren | Inspeccionar `.spec.containers[*].resources` y `.status.qosClass` |
| `oom-demo` queda `ContainerCreating` | La imagen todavía se está descargando | Eventos del Pod y conectividad al registro |
| Termina con otro código | El proceso falló antes de agotar memoria | `describe`, estado terminado y logs |
| Se esperaban reinicios | Se pasó por alto `restartPolicy: Never` | Verificar `restartCount=0` y `phase=Failed` |
| Se confunde throttling con OOM | CPU y memoria tienen mecanismos distintos | CPU retrasa ejecución; memoria puede terminar el proceso |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/06_lab_requests_limits_y_qos.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 06_lab_requests_limits_y_qos
```

## 10. Limpieza

```bash
bash 03/cleanup/06_lab_requests_limits_y_qos.cleanup.sh
```

El cleanup es idempotente, espera la desaparición del namespace y borra únicamente
`taskflow-limits` y `/tmp/lab-k8s-limits`.
