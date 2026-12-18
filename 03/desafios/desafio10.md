MÓDULO 03 · KUBERNETES

Namespace declarativo, Pod suelto,
inspección y mortalidad
Desafío · 10_lab_pods_basicos

Objetivo
Resolver el ejercicio Namespace declarativo, Pod suelto, inspección y mortalidad del
módulo 03. El script generador deja el escenario armado; la tarea es completar la consigna y
verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-pods

Namespace

taskflow-pods

Imágenes

busybox:1.36, nginx:1.27-alpine

Consigna
1. Crea el namespace y el Pod con un solo apply: kubectl apply -f ns-pod.yaml
2. Espera a que el Pod esté Ready: kubectl -n taskflow-pods wait --for=condition=Ready
pod/primer-pod --timeout=90s
3. Confirma el aislamiento: en dos terminales, listá los pods con -A y sin -A y compará.
4. Inspeccioná el Pod: kubectl -n taskflow-pods get pod primer-pod -o wide
5. Detallá el spec: kubectl -n taskflow-pods describe pod primer-pod
6. Levantá el Pod secundario: kubectl apply -f pod-secundario.yaml
7. Verificá que no se auto-repara: borrá primer-pod (kubectl -n taskflow-pods delete pod primerpod) y comprobá que NO vuelve a aparecer: kubectl -n taskflow-pods get pod
8. Compará con un Deployment (solo visualizar, no hace falta crearlo): kubectl create deployment
web --image=nginx:1.27-alpine -n taskflow-pods --dry-run=client -o yaml
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Namespace y Pod con un solo apply
kubectl apply -f ns-pod.yaml
kubectl -n taskflow-pods wait --for=condition=Ready pod/primer-pod --timeout=90s
kubectl -n taskflow-pods get pod primer-pod -o wide

Un solo archivo contiene dos objetos separados por --- : el namespace se crea antes que el Pod
porque el apiserver los procesa en orden.
NAME
primer-pod

READY
1/1

STATUS
Running

RESTARTS
0

AGE
...

IP
10.42.x.x

NODE
k3d-tf-lab-agent-0

Aislamiento: sin `-n` no se ve nada
# Terminal A (namespace por defecto):
kubectl get pod
# Terminal B:
kubectl get pod -A | grep taskflow-pods

Sin -n la consulta va al namespace default : el Pod no aparece. Con -A aparece en la fila de
taskflow-pods . Ese es el aislamiento por namespace: los objetos viven en un espacio de nombres
y sólo se ven desde el mismo (o con -A ).

Inspección: `get -o wide` y `describe`
kubectl -n taskflow-pods get pod primer-pod -o wide
kubectl -n taskflow-pods describe pod primer-pod

get -o wide muestra el nodo y la IP del Pod: son datos de status .
describe combina el spec (imagen, recursos, puertos) con el status

(condiciones, eventos, contenedor corriendo). Es la primera herramienta de troubleshooting: abajo
de todo aparecen los Events.
kubectl -n taskflow-pods get pod primer-pod \
-o jsonpath='{.spec.containers[0].resources.requests.cpu}{"\n"}'
# 50m

Segundo Pod: el escenario de diagnóstico
kubectl apply -f pod-secundario.yaml
kubectl -n taskflow-pods wait --for=condition=Ready pod/pod-diagnostico --timeout=90s
kubectl -n taskflow-pods get pod

Ahora hay dos Pods en el namespace, cada uno con sus etiquetas ( app=demo-pod /
app=diagnostico ).
kubectl -n taskflow-pods logs -f pod-diagnostico
# sigo vivo 12:00:01
# sigo vivo 12:00:11

Mortalidad: el Pod suelto NO se auto-repara
Este es el punto central del ejercicio. Un Pod creado directamente (sin controlador detrás) no
tiene nada que lo reemplace:
kubectl -n taskflow-pods delete pod primer-pod
sleep 5
kubectl -n taskflow-pods get pod
# NAME
READY
STATUS
RESTARTS
AGE
# pod-diagnostico
1/1
Running
0
...
#
^ primer-pod ya no está, y nadie lo vuelve a crear

Lo que observás:
delete pod es definitivo: borra el objeto y su contenedor.

No hay ReplicaSet ni otro controlador vigilando: nadie lo recrea.
Sólo lo crearía de nuevo alguien (o algo) que vuelva a aplicar el manifiesto.

Contraste: un Deployment sí tiene controlador
kubectl create deployment web --image=nginx:1.27-alpine \
-n taskflow-pods --dry-run=client -o yaml

El dry-run imprime el YAML de un Deployment sin aplicarlo (por eso el get deployment web
posterior no encuentra nada). Un Deployment tiene un ReplicaSet detrás que, al borrar un Pod,
crea otro al instante: ésa es la diferencia con el Pod suelto del paso anterior.
### Verificaciones finales esperadas
Qué mirarResultado kubectl get ns taskflow-pods existe kubectl -n taskflow-pods get pod
primer-pod Running antes del delete Tras delete pod primer-pod no vuelve a aparecer poddiagnostico sigue Running kubectl get pod (sin -n )no muestra nada del lab kubectl create
deployment ... --dry-run genera el YAML, no crea nada

devops-taskflow · módulo 03 · 10_lab_pods_basicos

