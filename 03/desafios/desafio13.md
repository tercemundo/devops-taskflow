MÓDULO 03 · KUBERNETES

Pod suelto vs Deployment: jerarquía Deploy > RS -> Pod y auto-reparación
Desafío · 13_lab_pod_vs_deployment_selfhealing

Objetivo
Resolver el ejercicio Pod suelto vs Deployment: jerarquía Deploy -> RS -> Pod y autoreparación del módulo 03. El script generador deja el escenario armado; la tarea es completar la
consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-selfhealing

Namespace

taskflow-selfhealing

Imágenes

nginx:1.27-alpine

Consigna
1. Crea el namespace: kubectl apply -f ns.yaml
2. Levantá el Pod suelto y el Deployment al mismo tiempo: kubectl apply -f pod-suelto.yaml -f
deployment.yaml
3. Esperá los 3 réplicas: kubectl -n taskflow-selfhealing rollout status deployment/web-selfhealing -timeout=120s
4. Mirá la jerarquía completa: kubectl -n taskflow-selfhealing get deploy,rs,pod -o wide (el nombre
del ReplicaSet lleva el hash del pod-template del Deployment).
5. Matar el Pod suelto: kubectl -n taskflow-selfhealing delete pod pod-suelto y comprobá que NO
vuelve: kubectl -n taskflow-selfhealing get pod
6. Matar un Pod del Deployment: borrá uno de sus pods con delete pod <nombre> y mirá cómo el
ReplicaSet lo reemplaza al instante: kubectl -n taskflow-selfhealing get pod -w
7. Verificá el balance: kubectl -n taskflow-selfhealing get pods -o wide (las 3 réplicas siguen, en
algún nodo del clúster).
8. Escalá el Deployment a 5 réplicas y observá cómo crece el ReplicaSet: kubectl -n taskflowselfhealing scale deployment/web-selfhealing --replicas=5 kubectl -n taskflow-selfhealing get
deploy,rs,pod
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Namespace y despliegue simultáneo
kubectl apply -f ns.yaml
kubectl apply -f pod-suelto.yaml -f deployment.yaml
kubectl -n taskflow-selfhealing rollout status deployment/web-selfhealing --timeout=180s
kubectl -n taskflow-selfhealing get pod

La jerarquía Deploy → RS → Pod
kubectl -n taskflow-selfhealing get deploy,rs,pod -o wide

NAME
deployment.apps/web-selfhealing

DESIRED
3

CURRENT
3

READY
3

NAME
replicaset.apps/web-selfhealing-6c64db46

DESIRED
3

CURRENT
3

READY
3

NAME
pod/pod-suelto
pod/web-selfhealing-6c64db46-…

READY
1/1
1/1

STATUS
Running
Running

NODE
…
…

El nombre del ReplicaSet lleva el hash del pod-template del Deployment
( web-selfhealing-6c64db46 ): si cambia el template, nace otro ReplicaSet y el Deployment hace el
rolling update.
DESIRED/CURRENT/READY del Deployment = lo que pide el controlador; el

ReplicaSet es quien realmente mantiene los Pods.
pod-suelto está en el mismo namespace pero no pertenece a la jerarquía.

Matar el Pod suelto: nadie lo reemplaza
kubectl -n taskflow-selfhealing delete pod pod-suelto
sleep 5
kubectl -n taskflow-selfhealing get pod
# sigue habiendo sólo los 3 Pods del Deployment

Mismo resultado que en el lab 10: sin controlador, el Pod no vuelve. Es el contraste que da sentido
al ejercicio.

Matar un Pod del Deployment: el ReplicaSet repone al instante
kubectl -n taskflow-selfhealing get pod -l app=web-selfhealing
kubectl -n taskflow-selfhealing delete pod <uno-de-ellos>
kubectl -n taskflow-selfhealing get pod -w

Al borrarlo, el ReplicaSet detecta current < desired y crea un Pod nuevo con otro nombre
aleatorio. En segundos volvés a tener 3 Pods Running :
el nombre cambia (los Pods son desechables),
el ReplicaSet es el que vigila ( selector con app: web-selfhealing ),
nadie toca el Deployment ni crea un segundo ReplicaSet.

Escalar a 5 réplicas
kubectl -n taskflow-selfhealing scale deployment/web-selfhealing --replicas=5
kubectl -n taskflow-selfhealing get deploy,rs,pod

DESIRED pasa a 5 y el mismo ReplicaSet crea dos Pods más: no aparece

un RS nuevo (el escalado no cambia el template).
Para ver el cambio de template (y por ende un RS nuevo) habría que editar,
por ejemplo, la imagen del Deployment: ahí sí hay rolling update.
kubectl -n taskflow-selfhealing get rs --sort-by=.metadata.creationTimestamp

### Verificaciones finales esperadas
Qué mirarResultado jerarquía1 Deployment → 1 ReplicaSet (con hash) → Pods borrar pod-suelto no
se recrea borrar un Pod del Deploymentvuelve a haber 3 Running con nombres nuevos scale -replicas=5 5 réplicas Ready, sigue un solo RS

devops-taskflow · módulo 03 · 13_lab_pod_vs_deployment_selfhealing

