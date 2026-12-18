MÓDULO 03 · KUBERNETES

El viaje del Pod: Scheduled, Pulling, Pulled y
troubleshooting de imágenes
Desafío · 12_lab_viaje_del_pod_events_y_logs

Objetivo
Resolver el ejercicio El viaje del Pod: Scheduled, Pulling, Pulled y troubleshooting de
imágenes del módulo 03. El script generador deja el escenario armado; la tarea es completar la
consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-viaje

Namespace

taskflow-viaje

Imágenes

nginx:1.27-alpine, nginx:9.9.9-no-existe

Consigna
1. Crea el namespace y el Pod: kubectl apply -f ns-pod.yaml
2. Seguí el viaje en vivo desde otra terminal: kubectl -n taskflow-viaje get pod viaje-web -w
3. Mirá el detalle del spec y el status: kubectl -n taskflow-viaje describe pod viaje-web
4. Revisá los eventos que cuentan la historia completa (Scheduled -> Pulling -> Pulled -> Created
-> Started): kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp
5. Probá el troubleshooting: aplicá pod-imagen-rota.yaml y mirá su describe y sus eventos
(ImagePullBackOff / ErrImagePull): kubectl apply -f pod-imagen-rota.yaml kubectl -n taskflow-viaje
describe pod pod-imagen-rota | tail -12
6. Corregí el nombre de imagen inexistente con kubectl set image sobre el Pod (o editándolo)
hasta que arranque: kubectl -n taskflow-viaje set image pod/pod-imagen-rota web=nginx:1.27alpine (nota: el campo image SÍ es actualizable en un Pod existente).
7. Volvé a mirar los eventos: kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp y
confirmá que el Pod quedó Running: kubectl -n taskflow-viaje get pod
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
El viaje en vivo
kubectl apply -f ns-pod.yaml
kubectl -n taskflow-viaje get pod viaje-web -w

-w muestra la transición Pending → Running apenas el kubelet termina de arrancar el contenedor.

Los eventos cuentan la historia
kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp

Scheduled
Pulling
Pulled
Created
Started

default-scheduler
kubelet
kubelet
kubelet
kubelet

Successfully assigned taskflow-viaje/viaje-web to k3d-…
spec.containers{nginx}: Pulling image "nginx:1.27-alpine"
spec.containers{nginx}: Successfully pulled image …
spec.containers{nginx}: Container created
spec.containers{nginx}: Container started

Cada evento es una etapa del viaje:
1. Scheduled: el scheduler eligió el nodo (o dijo por qué no podía). 2. Pulling: el kubelet pidió la
imagen al registry. 3. Pulled: la imagen llegó al nodo (o ya estaba y la verificó). 4. Created /
Started: runtime creó y arrancó el contenedor.
kubectl -n taskflow-viaje describe pod viaje-web

describe junta el viaje completo: Name/Namespace/Node del lado del spec, Status , Conditions

( Ready: True ), Events al final. Es el primer comando de troubleshooting ante un Pod que no
arranca.

Troubleshooting: imagen inexistente
kubectl apply -f pod-imagen-rota.yaml
kubectl -n taskflow-viaje describe pod pod-imagen-rota | tail -12

Warning
Warning

ErrImagePull … Failed to pull image "nginx:9.9.9-no-existe": …
ImagePullBackOff … Back-off pulling image "nginx:9.9.9-no-existe"

ErrImagePull : el intento de pull falló (imagen inexistente, sin

permisos, red caída).
ImagePullBackOff : el kubelet reintenta con back-off creciente; el Pod

queda en fase Pending con el contenedor en waiting .
kubectl -n taskflow-viaje get pod pod-imagen-rota
# NAME
READY
STATUS
RESTARTS
# pod-imagen-rota 0/1
ImagePullBackOff
0

AGE
…

Los eventos distinguen de un vistazo un problema de pull de un problema de ejecución
( CrashLoopBackOff , que aparece después de que la imagen llegó y el proceso falló).

Corregir con `kubectl set image`
kubectl -n taskflow-viaje set image pod/pod-imagen-rota web=nginx:1.27-alpine
kubectl -n taskflow-viaje get pod pod-imagen-rota -w

El campo image sí es actualizable en un Pod existente (a diferencia de restartPolicy o los
volúmenes). El kubelet vuelve a intentar el pull con el nombre corregido y el Pod pasa a Running ;
los eventos muestran el nuevo Pulling → Pulled → Created → Started .
kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp | tail -5

Estado final
kubectl -n taskflow-viaje get pod
# NAME
READY
STATUS
# pod-imagen-rota 1/1
Running
# viaje-web
1/1
Running

RESTARTS
0
0

AGE
…
…

### Verificaciones finales esperadas
Qué mirarResultado viaje-web Running con eventos Scheduled/Pulling/Pulled/Started describe
viaje-web nodo asignado, Ready: True , containerID real pod-imagen-rota entra en ErrImagePull /
ImagePullBackOff eventos del Pod roto Failed to pull image / Back-off pulling image tras set
image pasa a Running con un pull posterior exitoso

devops-taskflow · módulo 03 · 12_lab_viaje_del_pod_events_y_logs

