MÓDULO 03 · KUBERNETES

StatefulSet: identidad estable, headless
Service y DNS por réplica
Desafío · 15_lab_statefulset_identidad_y_dns

Objetivo
Resolver el ejercicio StatefulSet: identidad estable, headless Service y DNS por réplica del
módulo 03. El script generador deja el escenario armado; la tarea es completar la consigna y
verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-sts

Namespace

taskflow-sts

Imágenes

nginx:1.27-alpine

Consigna
1. Crea namespace y Service sin clusterIP: kubectl apply -f ns.yaml -f service-headless.yaml
2. Levantá el StatefulSet: kubectl apply -f statefulset.yaml
3. Observá el orden de creación (uno por uno, del 0 al 2): kubectl -n taskflow-sts get pod -w y
después kubectl -n taskflow-sts get pod
4. Mirá la jerarquía y los volúmenes: kubectl -n taskflow-sts get sts,pvc,pod
5. Probá el DNS por réplica desde un Pod cliente: kubectl -n taskflow-sts run dns --rm -it -restart=Never --image=busybox:1.36 -- sh -c 'nslookup web-sts-0.web-headless; nslookup web-sts1.web-headless; nslookup web-sts-2.web-headless'
6. Mirá la IP de cada réplica y comprobá que es distinta y estable: kubectl -n taskflow-sts get pod o wide
7. Borrá la réplica 1 y mirá cómo vuelve con el MISMO nombre y el MISMO PVC: kubectl -n
taskflow-sts delete pod web-sts-1 kubectl -n taskflow-sts get pod,pvc
8. Escalá a 5 y después volvé a 3: kubectl -n taskflow-sts scale sts/web-sts --replicas=5 kubectl -n
taskflow-sts scale sts/web-sts --replicas=3 (el orden de borrado es inverso: 4, 3).
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Namespace, Service headless y StatefulSet
kubectl apply -f ns.yaml -f service-headless.yaml
kubectl apply -f statefulset.yaml
kubectl -n taskflow-sts get pod -w

La creación es ordenada: web-sts-0 , después web-sts-1 , después web-sts-2 — cada uno sólo
arranca cuando el anterior está Ready ( podManagementPolicy: OrderedReady , el default).

Identidad: nombres ordinales y un PVC por réplica
kubectl -n taskflow-sts get sts,svc,pvc,pod

NAME
READY
statefulset/web-sts
3
NAME
TYPE
service/web-headless

AGE
…

CLUSTER-IP
None
…

…

NAME
STATUS
VOLUME
persistentvolumeclaim/www-web-sts-0
Bound
persistentvolumeclaim/www-web-sts-1
Bound
persistentvolumeclaim/www-web-sts-2
Bound
NAME
READY
pod/web-sts-0
1/1
pod/web-sts-1
1/1
pod/web-sts-2
1/1

pvc-…
pvc-…
pvc-…

STATUS
Running
Running
Running

El nombre del Pod incluye el ordinal ( -0 , -1 , -2 ): es su identidad.
volumeClaimTemplates crea un PVC por Pod ( www-web-sts-N ), no uno

compartido: cada réplica tiene su propio disco.

DNS por réplica (gracias al Service headless)
Con clusterIP: None el DNS devuelve las IPs de los Pods, y el StatefulSet publica un registro por
ordinal:
kubectl -n taskflow-sts run dns --rm -it --restart=Never --image=busybox:1.36 -- \
sh -c 'nslookup web-sts-0.web-headless; nslookup web-sts-1.web-headless'

Name:
Address:

web-sts-0.web-headless
10.42.x.x

Formato: <pod>.<servicio>.<namespace>.svc.cluster.local . Como cada Pod tiene IP propia y
nombre propio, algo puede apuntar directamente a una réplica (bases de réplica, nodos de una
cola, etc.). Con un Service normal no se puede: sólo hay un clusterIP que balancea.

Borrar la réplica 1: mismo nombre, mismo PVC, otro UID
kubectl -n taskflow-sts get pod web-sts-1 -o jsonpath='{.metadata.uid}{"\n"}'
kubectl -n taskflow-sts delete pod web-sts-1
kubectl -n taskflow-sts get pod web-sts-1 -o jsonpath='{.metadata.uid}{"\n"}'
kubectl -n taskflow-sts get pvc www-web-sts-1 -o jsonpath='{.metadata.uid}{"\n"}'

Al borrarlo, el StatefulSet recrea web-sts-1 (mismo nombre, otro UID) y le reasigna el mismo
PVC (mismo UID): el disco y el nombre sobreviven al Pod. Esa es la identidad estable. En un
Deployment el Pod nuevo tendría un nombre aleatorio y, sin volumeClaimTemplate , ni siquiera un
disco propio.

Escalar 3 → 5 → 3
kubectl -n taskflow-sts scale sts/web-sts --replicas=5
kubectl -n taskflow-sts get pod
# web-sts-0 … web-sts-4
kubectl -n taskflow-sts scale sts/web-sts --replicas=3
kubectl -n taskflow-sts get pod
# web-sts-0 web-sts-1 web-sts-2

Escalar hacia arriba agrega ordinales en orden ( -3 , luego -4 ).
Escalar hacia abajo borra en orden inverso ( -4 , luego -3 ): las
réplicas con índice menor nunca se tocan.
Los PVC no se borran al bajar de réplica: www-web-sts-3/4 quedan
(y se reusan si volvés a escalar). Sólo el borrado del namespace los elimina.
### Verificaciones finales esperadas
Qué mirarResultado svc/web-headless clusterIP: None Pods web-sts-0/1/2 , creados en orden
PVCs www-web-sts-0/1/2 , todos Bound nslookup web-sts-N.web-headless resuelve la IP de cada
réplica delete web-sts-1 vuelve con el mismo nombre y el mismo PVC escalar 5 → 3se borran -4 y
-3 (orden inverso)

devops-taskflow · módulo 03 · 15_lab_statefulset_identidad_y_dns

