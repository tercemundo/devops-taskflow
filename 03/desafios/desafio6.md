MÓDULO 03 · KUBERNETES

requests, limits, QoS y OOMKilled
Desafío · 06_lab_requests_limits_y_qos

Objetivo
Resolver el ejercicio requests, limits, QoS y OOMKilled del módulo 03. El script generador deja
el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-limits

Namespace

taskflow-limits

Imágenes

busybox:1.36, python:3.12-slim

Consigna
1. Crea el namespace: kubectl create ns taskflow-limits
2. Aplica qos-pods.yaml y espera listos los tres Pods.
3. Comprueba las clases Guaranteed, Burstable y BestEffort, y sus requests/limits.
4. Aplica oom-demo.yaml y observa su estado hasta OOMKilled.
5. Verifica reason=OOMKilled, exitCode=137 y restartCount=0 (restartPolicy: Never).
6. Explica por que CPU excedida provoca throttling y memoria excedida provoca OOM.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Aplicar y esperar los tres Pods de QoS
kubectl create ns taskflow-limits
kubectl apply -f qos-pods.yaml
for pod in qos-guaranteed qos-burstable qos-besteffort; do
kubectl -n taskflow-limits wait --for=condition=Ready \
pod/$pod --timeout=240s
done
kubectl -n taskflow-limits get pods \
qos-guaranteed qos-burstable qos-besteffort -o wide

Los tres deben llegar a READY 1/1 y STATUS Running . La clase QoS se calcula a partir de los
recursos declarados; no se escribe manualmente en el manifiesto.

Verificar requests, limits y clase exacta
Una vista compacta de cada Pod:
for pod in qos-guaranteed qos-burstable qos-besteffort; do
kubectl -n taskflow-limits get pod $pod \
-o jsonpath='{.metadata.name}{" QoS="}{.status.qosClass}{"\n"}{" requests: cpu="}
{.spec.containers[0].resources.requests.cpu}{" memory="}
{.spec.containers[0].resources.requests.memory}{"\n"}{" limits:
cpu="}
{.spec.containers[0].resources.limits.cpu}{" memory="}
{.spec.containers[0].resources.limits.memory}{"\n\n"}'
done

Resultado esperado:
PodCPU requests / limitsMemoria requests / limitsQoS qos-guaranteed 100m / 100m 64Mi /
64Mi Guaranteed qos-burstable 50m / 100m 32Mi / 64Mi Burstable qos-besteffort sin definir / sin
definirsin definir / sin definir BestEffort
También se puede consultar directamente:
kubectl -n taskflow-limits get pod qos-guaranteed \
-o jsonpath='{.status.qosClass}{"\n"}'
# Guaranteed
kubectl -n taskflow-limits get pod qos-burstable \
-o jsonpath='{.status.qosClass}{"\n"}'
# Burstable
kubectl -n taskflow-limits get pod qos-besteffort \
-o jsonpath='{.status.qosClass}{"\n"}'
# BestEffort

Para Guaranteed , cada contenedor debe tener requests y limits de CPU y de memoria, con
valores iguales para cada recurso. Para BestEffort , ningún contenedor puede declarar requests ni
limits. Burstable cubre los demás casos: hay al menos un request o limit, pero la configuración no
cumple todos los requisitos de Guaranteed .

Provocar y comprobar `OOMKilled`
Aplicar el consumidor de memoria:
kubectl apply -f oom-demo.yaml
kubectl -n taskflow-limits get pod oom-demo -w

Primero puede aparecer ContainerCreating mientras se descarga la imagen. Después el proceso
consume memoria hasta que el cgroup alcanza 64Mi . Cuando el Pod quede terminado, presionar
Ctrl+C y leer el estado estructurado:
kubectl -n taskflow-limits get pod oom-demo \
-o jsonpath='reason={.status.containerStatuses[0].state.terminated.reason}{"\n"}exitCode=
{.status.containerStatuses[0].state.terminated.exitCode}{"\n"}restarts=
{.status.containerStatuses[0].restartCount}{"\n"}phase={.status.phase}{"\n"}restartPolicy=
{.spec.restartPolicy}{"\n"}'

Debe mostrar:
reason=OOMKilled
exitCode=137
restarts=0
phase=Failed
restartPolicy=Never

El evento y el estado del contenedor también se ven con:
kubectl -n taskflow-limits describe pod oom-demo

137 = 128 + 9 : es la convención para un proceso terminado por SIGKILL (señal 9). Con
restartPolicy: Never , kubelet registra la terminación pero **no vuelve a iniciar el contenedor**.

Por eso no hay CrashLoopBackOff ni incrementos de restartCount : el experimento ocurre una sola
vez.
La columna STATUS de una salida tabular puede variar según la versión de
Kubernetes. La verificación determinista es state.terminated.reason=OOMKilled ,
exitCode=137 , restartCount=0 y phase=Failed .

Qué significan requests y limits
CampoFunción principal requests.cpu Cantidad usada por el scheduler para decidir si el Pod cabe
en un nodo; también influye en el reparto relativo de CPU bajo contención
requests.memory Cantidad de memoria considerada por el scheduler y relevante al evaluar
presión/reclaim limits.cpu Cuota máxima de CPU que el contenedor puede consumir en cada
período de control limits.memory Máximo de memoria utilizable por el cgroup del contenedor
Un request no es una partición exclusiva del nodo ni un límite de uso. Un limit tampoco cambia
la cantidad que el scheduler reservó: esa decisión se basa en requests.

CPU throttling vs memoria OOM
### CPU: recurso compresible
Si un proceso intenta usar más CPU que su límite, no necesita ser eliminado. El kernel retrasa su
ejecución durante el resto del período de la cuota: eso es CPU throttling. El contenedor sigue
vivo, aunque su latencia puede aumentar.
### Memoria: no se “estrangula” como la CPU
La memoria ya asignada no puede comprimirse deteniendo temporalmente al proceso. Cuando el
cgroup alcanza su límite y no puede recuperar memoria suficiente, el OOM killer del kernel termina

un proceso. Kubernetes expone ese resultado como OOMKilled ; normalmente el código es 137 .
SituaciónMecanismo¿Se reinicia aquí? Uso de CPU por encima del límiteThrottling del cgroupNo
Uso de memoria hasta agotar el límiteOOM killer + OOMKilled No, porque el Pod usa
restartPolicy: Never

Con otra política de reinicio, kubelet podría iniciar **un contenedor nuevo dentro del mismo Pod**.
Eso sería distinto de mover o recrear el Pod completo.

Para qué sirve QoS
Kubernetes usa la clase QoS como una de las señales para decisiones bajo presión de recursos,
especialmente en el orden de desalojo de Pods por presión en el nodo. En términos generales,
Guaranteed ofrece mayor protección que Burstable , y ésta que BestEffort .
No es una garantía absoluta ni una prioridad de scheduler: también importan el uso real respecto
de los requests, el recurso que escasea y el estado del nodo. Tampoco impide que un contenedor
Guaranteed reciba OOM si alcanza su propio límite.

Respuesta ejecutable y verificaciones finales
Desde la raíz del repositorio:
bash 03/soluciones/06_lab_requests_limits_y_qos.answers.sh

Si faltan los YAML, la respuesta ejecuta el setup. Luego aplica los recursos, espera los Pods QoS y
el OOM, y comprueba todas las clases, requests, limits, reason , exitCode , restartCount , fase final
y política de reinicio.

Errores comunes
ProblemaCausa probableQué revisar Un Pod QoS queda Pending No alcanza CPU/memoria según
requests kubectl -n taskflow-limits describe pod <pod> , sección Events La clase no es la
esperadaFalta un request/limit o requests y limits difierenInspeccionar
.spec.containers[*].resources y .status.qosClass oom-demo queda ContainerCreating La imagen
todavía se está descargandoEventos del Pod y conectividad al registro Termina con otro códigoEl
proceso falló antes de agotar memoria describe , estado terminado y logs Se esperaban reiniciosSe
pasó por alto restartPolicy: Never Verificar restartCount=0 y phase=Failed Se confunde throttling
con OOMCPU y memoria tienen mecanismos distintosCPU retrasa ejecución; memoria puede
terminar el proceso

devops-taskflow · módulo 03 · 06_lab_requests_limits_y_qos

