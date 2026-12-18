MÓDULO 08 · PROYECTO INTEGRADOR

03_lab_despliegue_k8s
Desafío · 03_lab_despliegue_k8s

Objetivo
Resolver el ejercicio 03_lab_despliegue_k8s del módulo 08. El script generador deja el escenario
armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-app-k8s

Namespace

taskflow-app

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Los objetos, y por qué cada uno
namespace taskflow-app
├── ConfigMap app-config
├── Secret db-credentials
├── StatefulSet mariadb + PVC
├── Service mariadb (headless)
├── Deployment backend-api ×2
├── Deployment audit-worker
└── Deployment frontend

AUDIT_URL, DB_HOST, DB_NAME
(no secreto)
MARIADB_*
(credenciales)
datos persistentes
DNS estable para el StatefulSet
+ Service backend-api:8000
+ Service audit-worker:8001
+ Service frontend:8080

ObjetoPor qué ese tipo StatefulSet para MariaDBNecesita identidad estable y un volumen propio
por réplica Deployment para los serviciosSon stateless: escalan y se reemplazan sin identidad
Service headless para MariaDB clusterIP: None : el DNS resuelve al pod, no a un VIP ConfigMap
vs SecretLo no-secreto va al ConfigMap; las credenciales, al Secret
MariaDB no es un Deployment. Un Deployment trata los pods como ganado
intercambiable; MariaDB necesita un nombre y un disco estables. El StatefulSet
le da mariadb-0 y su PVC data-mariadb-0 , que sobrevive a un reinicio del
pod.

ConfigMap vs Secret: la separación que importa
# ConfigMap app-config (visible en kubectl get cm -o yaml)
AUDIT_URL: "http://audit-worker:8001"
DB_HOST: "mariadb"
DB_NAME: "taskflow"

# Deployment backend-api: las credenciales vienen del Secret
env:
- name: DB_USER
valueFrom:
secretKeyRef: {name: db-credentials, key: MARIADB_USER}
- name: DB_PASS
valueFrom:
secretKeyRef: {name: db-credentials, key: MARIADB_PASSWORD}

Por qué el Secret no va en el manifiesto. Un Secret versionado en Git es
una contraseña en texto claro (base64 no es cifrado). En el lab se crea
aparte con kubectl create secret ; en producción lo genera un gestor de
secretos (el módulo 07 lo hace con External Secrets + Vault).

La answers.sh verifica explícitamente que DB_USER / DB_PASS referencian db-credentials y no están
escritos como value: plano en el Deployment.

readiness vs liveness: dos preguntas distintas
readinessProbe:
httpGet: {path: /health/ready, port: http}
livenessProbe:
httpGet: {path: /health/live, port: http}

# ¿puede recibir tráfico?
# ¿está vivo el proceso?

ProbeSi fallaQué NO debe hacer readinessEl pod sale del Service (deja de recibir tráfico)No
reinicia el pod livenesskubelet reinicia el contenedorNo debe depender de servicios externos
El error clásico. Poner la dependencia de la base de datos en el
liveness: si MariaDB tarda, el liveness falla, kubelet reinicia el backend
en bucle ( CrashLoopBackOff ) justo cuando sólo había que esperar. La
dependencia de la DB va en el readiness ( /health/ready hace SELECT 1 );
el liveness sólo pregunta si el proceso responde.

Por eso /health/ready ejecuta SELECT 1 y garantiza que el esquema exista, mientras
/health/live devuelve {"status":"alive"} sin tocar la DB.

El bug que sólo aparece con MariaDB lenta
Al desplegar, el backend arrancaba antes que MariaDB estuviera lista. El startup atrapaba el error
de create_all() y no reintentaba:
readiness: 200 (SELECT 1 funciona)
POST /api/tasks: 500 Table 'taskflow.tasks' doesn't exist

El readiness decía "listo" pero la tabla no existía. El fix fue una inicialización perezosa del
esquema:
_schema_engines = set()
def ensure_schema(bind=None):
bind = bind if bind is not None else engine
key = str(bind.url)
if key in _schema_engines:
return
Base.metadata.create_all(bind=bind)
_schema_engines.add(key)
@app.get("/health/ready")
def readiness(db: Session = Depends(get_db)):
db.execute(text("SELECT 1"))
ensure_schema(db.get_bind())
# el esquema también es parte del "ready"
return {"status": "ready"}

La lección. "La DB responde" ( SELECT 1 ) no es lo mismo que "la app puede
trabajar" (las tablas existen). El readiness debe reflejar la condición real
para servir tráfico, no sólo que el socket abra. Y se indexa por motor para

que los tests (SQLite) y el runtime (MariaDB) no compartan bandera.

Acceso sin Ingress: `port-forward`
Antes del lab 04 no hay Ingress. Se prueba el flujo real con un túnel al Service del frontend, que
hace proxy /api/ → backend :
kubectl -n taskflow-app port-forward svc/frontend 18090:8080 &
curl -s http://127.0.0.1:18090/
# SPA
curl -s -X POST -H 'Content-Type: application/json' \
-d '{"title":"hola"}' http://127.0.0.1:18090/api/tasks
curl -s http://127.0.0.1:18090/api/tasks
kubectl -n taskflow-app logs -l app=audit-worker --tail=5

- SPA:
- crear:
- listar:
- audit:

200
{"id":1,"title":"hola","done":false}
[{"id":1,"title":"hola","done":false}]
[AUDIT] TASK_CREATED -> Task #1: hola

Por qué al Service y no al pod. Un port-forward svc/... usa el balanceo
de Kubernetes y sobrevive a que un pod se reemplace; al pod directo ( pod/x )
se corta si el pod muere. Para probar el *servicio*, se apunta al Service.

Rolling update sin downtime
strategy:
type: RollingUpdate
rollingUpdate:
maxSurge: 1
maxUnavailable: 0

# puede crear 1 pod extra
# nunca deja menos de los deseados

Con maxUnavailable: 0 , Kubernetes primero levanta el pod nuevo y espera que esté Ready antes
de bajar el viejo. Si el nuevo nunca llega a Ready , el rollout se frena y el servicio sigue en la
versión anterior: un mal deploy no tumba el servicio.
maxUnavailable: 0 depende del readiness. Sin un readiness correcto,

Kubernetes considera "listo" al pod nuevo demasiado pronto y baja el viejo con
el reemplazo todavía sin servir. Es la misma probe del punto 3: todo el
mecanismo de rollout se apoya en ella.

Verificaciones del `answers.sh`
#Verificación 1Escenario y clúster responden 2 deploy.sh aplica y espera 3Los 9 objetos base
existen 4Todo Ready (rollout status real) 5Las 3 imágenes usan el tag pedido (no latest ) 6PVC de
MariaDB Bound 7El Secret tiene las claves (sin mostrar valores) 8 DB_USER / DB_PASS vienen del
Secret 9readiness= /health/ready , liveness= /health/live 10Flujo real por port-forward: SPA,
POST, GET persistido 11El evento llega al audit-worker 12 maxUnavailable=0 en el backend
RESULTADO: todas las verificaciones OK

Errores comunes
SíntomaCausaSolución ImagePullBackOff El nodo no alcanza el registryLab 00: conectar registry +
certs.d CrashLoopBackOff del backendDB en el liveness (error clásico)Mover la dependencia al
readiness readiness 200 pero POST da 500Esquema no creadoInicialización perezosa
( ensure_schema ) MariaDB Pending PVC sin storageClass storageClassName: local-path Table
doesn't exist intermitenteBackend arranca antes que MariaDBreadiness con ensure_schema El
Secret "no existe"Se aplicó el manifiesto sin crearlo deploy.sh lo crea aparte, idempotente portforward se cortaSe apuntó al pod, que se reinicióApuntar al Service

Para producción (lo que el lab **no** hace)
LabProducción MariaDB de 1 réplicaOperador (ej. MariaDB Operator) con réplicas y failover Secret
creado a manoExternal Secrets / Sealed Secrets / Vault local-path (disco del nodo)StorageClass
de red (Ceph, EBS) con réplicas Sin límites afinados requests / limits por profiling + VPA/HPA
replicas: 2 fijoHPA por CPU/memoria o métricas de negocio Un namespaceNamespaces por
entorno + NetworkPolicies Sin PDB PodDisruptionBudget para sobrevivir a drenajes del nodo

devops-taskflow · módulo 08 · 03_lab_despliegue_k8s

