MÓDULO 03 · KUBERNETES

Pods, Deployments, RollingUpdate, Rollback y
Canary
Desafío · 01_lab_pods_deployments_estrategias

Objetivo
Resolver el ejercicio Pods, Deployments, RollingUpdate, Rollback y Canary del módulo 03. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-workloads

Imágenes

nginx:1.25-alpine, nginx:1.27-alpine

Consigna
1. Crea el namespace: kubectl create ns taskflow-lab
2. Aplica deployment-v1.yaml y observa los Pods: kubectl -n taskflow-lab get pods -o wide
3. Inspecciona eventos y detalles de un Pod: kubectl -n taskflow-lab describe pod <nombre>
4. Ejecuta un Rolling Update a nginx:1.27-alpine: kubectl -n taskflow-lab set image
deployment/taskflow-web nginx=nginx:1.27-alpine kubectl -n taskflow-lab rollout status
deployment/taskflow-web
5. Simula un despliegue roto (nginx:tag-inexistente), verifica el fallo y haz rollback: kubectl -n
taskflow-lab rollout undo deployment/taskflow-web
6. Despliega deployment-canary.yaml y crea un Service ClusterIP con selector 'app: taskflow-web'
para balancear 75% trafico a v1 (3 replicas) y 25% a v2 canary (1 replica).
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — namespace
kubectl create ns taskflow-lab
kubectl get ns taskflow-lab

Paso 2 — desplegar v1 y observar los Pods
kubectl apply -f deployment-v1.yaml
kubectl -n taskflow-lab get deploy
kubectl -n taskflow-lab get pods -o wide
kubectl -n taskflow-lab get rs

Esperar a los 3 réplicas listas:
kubectl -n taskflow-lab rollout status deployment/taskflow-web --timeout=120s
kubectl -n taskflow-lab get pods

NAME
taskflow-web-5f7c9d8b4-2xk9p
taskflow-web-5f7c9d8b4-7qm4t
taskflow-web-5f7c9d8b4-9lwzd

READY
1/1
1/1
1/1

STATUS
Running
Running
Running

RESTARTS
0
0
0

AGE
30s
30s
30s

Filtrar por label (preparado para el paso Canary):
kubectl -n taskflow-lab get pods -l app=taskflow-web -L version,track
kubectl -n taskflow-lab get deploy taskflow-web -o yaml | grep -A6 strategy

Paso 3 — inspección
POD=$(kubectl -n taskflow-lab get pods -l app=taskflow-web -o
jsonpath='{.items[0].metadata.name}')
kubectl -n taskflow-lab describe pod $POD

Qué mirar en el describe :
Events (abajo de todo): Scheduled , Pulling , Created , Started
Containers → Limits/Requests: cpu 50m/100m , memory 64Mi/128Mi
Readiness: este manifiesto no define una sonda; Ready sólo refleja que el contenedor arrancó
Eventos recientes del namespace y del pod:
kubectl -n taskflow-lab get events --sort-by=.lastTimestamp | tail -15
kubectl -n taskflow-lab describe pod $POD | sed -n '/Events/,$p'

Verificación de consumo real (Scheduler y QoS):
kubectl -n taskflow-lab top pod 2>/dev/null || echo "(instalá metrics-server)"
kubectl -n taskflow-lab describe deploy taskflow-web | grep -A5 'Limits\|Requests'

Paso 4 — Rolling Update a `nginx:1.27-alpine`
kubectl -n taskflow-lab set image deployment/taskflow-web nginx=nginx:1.27-alpine
kubectl -n taskflow-lab rollout status deployment/taskflow-web

Ver cómo se crean/reemplazan RéplicaSets ( maxSurge: 1 , maxUnavailable: 0 → nunca hay menos
de 3 pods disponibles):
kubectl -n taskflow-lab get rs -w

En otra terminal:
kubectl -n taskflow-lab get pods -w

taskflow-web-5f7c9d8b4-...
taskflow-web-6b8d4e9f1-...

Terminating
ContainerCreating → Running

← nuevo RS (v2)

Estado e historial:
kubectl -n taskflow-lab rollout history deployment/taskflow-web
kubectl -n taskflow-lab get deploy taskflow-web -o
jsonpath='{.spec.template.spec.containers[0].image}'; echo
# → nginx:1.27-alpine

Paso 5 — despliegue roto + rollback
kubectl -n taskflow-lab set image deployment/taskflow-web nginx=nginx:1.99-no-existe

Observar el fallo (con timeout del cliente para no quedar colgado):
kubectl -n taskflow-lab rollout status deployment/taskflow-web --timeout=30s || true

Ese timeout sólo deja de esperar kubectl ; no demuestra que el Deployment haya registrado
ProgressDeadlineExceeded . La condición del controlador tiene, por defecto, un plazo de 600 s y no
hace falta esperarla para diagnosticar el error de imagen.
Diagnóstico:
kubectl -n taskflow-lab get pods
# → el Pod nuevo queda ImagePullBackOff / ErrImagePull
kubectl -n taskflow-lab describe pod <pod-nuevo> | sed -n '/Events/,$p'
# → Failed to pull image "nginx:1.99-no-existe": not found / manifest unknown
kubectl -n taskflow-lab get rs
# Con maxSurge=1 y maxUnavailable=0, el RS roto suele quedar Desired=1,
# Available=0; el RS anterior conserva sus 3 réplicas disponibles.

Rollback:

kubectl -n taskflow-lab rollout undo deployment/taskflow-web
kubectl -n taskflow-lab rollout status deployment/taskflow-web
kubectl -n taskflow-lab get pods -l app=taskflow-web -o jsonpath='{range .items[*]}
{.metadata.name}{"\t"}{.spec.containers[0].image}{"\n"}{end}'
# → todas con nginx:1.27-alpine
kubectl -n taskflow-lab rollout history deployment/taskflow-web

Como alternativa al rollback anterior se puede indicar una revisión concreta. No la ejecutes
además del flujo principal: en este ejemplo la revisión 1 usa nginx:1.25-alpine y cambiaría el
estado final esperado.
kubectl -n taskflow-lab rollout undo deployment/taskflow-web --to-revision=1

Paso 6 — despliegue Canary (75% v1 / 25% v2)
kubectl apply -f deployment-canary.yaml
kubectl -n taskflow-lab get deploy,pods -o wide
kubectl -n taskflow-lab get pods -l app=taskflow-web -L version,track

NAME
taskflow-web-xxxxx (v1)
taskflow-web-canary-yyyyy (v2)

READY
1/1
1/1

TRACK
<none>
canary

VERSION
v1
← 3 réplicas
v2
← 1 réplica

### Service ClusterIP que balancea a ambas
cat > service-taskflow.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
name: taskflow-web-svc
namespace: taskflow-lab
spec:
type: ClusterIP
selector:
app: taskflow-web
#
label común a AMBOS deployments
ports:
- name: http
port: 80
targetPort: 80
EOF

✅

kubectl apply -f service-taskflow.yaml

### Comprobar los endpoints (3 + 1 = 4 IPs)
kubectl -n taskflow-lab get svc taskflow-web-svc
kubectl -n taskflow-lab get endpoints taskflow-web-svc

NAME
taskflow-web-svc

ENDPOINTS
PORTS
10.244.0.5:80,10.244.0.6:80,10.244.0.7:80 + 10.244.0.8:80

Por qué es 75/25 nominal: el Service tiene 3 endpoints estables y 1 canary, sin pesos. Eso da
una proporción estadística esperada de nuevas conexiones, **no una garantía de exactamente
75/25 requests**: influyen el modo de kube-proxy, las conexiones persistentes y el tamaño de la
muestra.

No usamos códigos HTTP ni el header Server para validar el reparto: no identifican el Deployment
y, después del Rolling Update, estable y canary usan la misma imagen nginx:1.27-alpine . La
verificación válida en este lab es la cantidad y procedencia de los endpoints:
kubectl -n taskflow-lab get endpointslice \
-l kubernetes.io/service-name=taskflow-web-svc -o yaml
# Cada endpoint Ready tiene targetRef.name con el Pod al que pertenece.

Para ponderación exacta o progresiva hacen falta mecanismos como Gateway API
( HTTPRoute.backendRefs[].weight ), Ingress canary, una service mesh o Argo Rollouts.
internalTrafficPolicy y externalTrafficPolicy de un Service core no asignan pesos.
### Escalar el canary a 0 (apagarlo)
kubectl -n taskflow-lab scale deploy/taskflow-web-canary --replicas=0
# o desactivarlo del balanceo sacando el selector compartido:
# kubectl -n taskflow-lab delete deploy taskflow-web-canary

Resumen de la estrategia
PasoComandoQué probar Crear kubectl apply -f deployment-v1.yaml 3 Pods, RS, labels
Inspeccionar describe pod , get events Events, limits, scheduler Actualizar set image
... RollingUpdate sin downtime ( maxUnavailable: 0 ) Romper set image ...:1.99-noexiste ImagePullBackOff conservando 3 réplicas disponibles Volver rollout undo Imagen y réplicas
originales Canary deployment-canary.yaml + Service 75/25 nominal por número de endpoints

Errores comunes
ProblemaCausaSolución No resources found Namespace equivocadoSiempre -n taskflow-lab
rollout status queda colgadoImagen inexistente esperando pull --timeout=90s y luego rollout
undo El Service no balancea al canarySelector con track: canary o version El selector debe ser
sólo app: taskflow-web Pods en Pending Sin recursos en el cluster describe pod → Events:
Insufficient cpu resource not found al aplicarNamespace taskflow-lab no creado kubectl create
ns taskflow-lab primero

devops-taskflow · módulo 03 · 01_lab_pods_deployments_estrategias

