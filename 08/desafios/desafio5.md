MÓDULO 08 · PROYECTO INTEGRADOR

05_lab_helm_gitops
Desafío · 05_lab_helm_gitops

Objetivo
Resolver el ejercicio 05_lab_helm_gitops del módulo 08. El script generador deja el escenario
armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-app-helm-gitops

Namespace

taskflow-app

Imágenes

mariadb:11.4

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Del manifiesto suelto al chart
En el lab 03 había YAML planos. Si mañana hay que desplegar lo mismo en "producción" con más
réplicas, se copian los archivos y se editan a mano: dos fuentes de verdad que se desincronizan.
Un chart separa plantilla (cómo) de valores (cuánto):
chart/taskflow/
├── Chart.yaml
├── values.yaml
├── values-prod.yaml
└── templates/
├── _helpers.tpl
├── configmap.yaml
├── mariadb.yaml
├── backend.yaml
├── audit.yaml
├── frontend.yaml
└── ingress.yaml

nombre, versión, appVersion
valores por defecto (dev)
sólo lo que cambia en prod
nombres y labels reutilizables
Service headless + StatefulSet
Service + Deployment
Service + Deployment
Service + Deployment
condicionado a .Values.ingress.enabled

helm template t chart/taskflow | grep -c '^kind:'
# 10 objetos
helm template t chart/taskflow -f chart/taskflow/values-prod.yaml | grep replicas

Dev ( values.yaml )Prod ( values-prod.yaml ) backend replicas: 2 backend replicas: 3 audit
replicas: 1 audit replicas: 2 MariaDB storage: 1Gi MariaDB storage: 5Gi
Una plantilla, dos entornos. La answers.sh verifica que prod sube a 3
réplicas y 5Gi sin que cambie ninguna plantilla. Es la prueba de que el
overlay funciona: sólo se sobreescriben valores.

El error de diseño: el chart no declara su propio Namespace
Primer intento de helm upgrade --install :
Error: unable to continue with install: Namespace "taskflow-app" ... exists and
cannot be imported into the current release: invalid ownership metadata ...

Y si el chart sí declara el Namespace , Helm intenta poseer el namespace donde él mismo se instala:
un recurso no puede ser dueño de su propio contenedor.
La solución es dejar que helm install -n <ns> --create-namespace lo cree:
helm upgrade --install taskflow chart/taskflow \
-n taskflow-app --create-namespace

Por qué. Helm anota cada objeto con meta.helm.sh/release-name para saber
qué gestiona. El namespace es el contenedor del release, no un objeto más
del release. Por eso la plantilla namespace.yaml del chart queda vacía a

propósito, con un comentario que lo explica.

Migrar recursos vivos a Helm (el problema real)
El lab 03 dejó los objetos creados con kubectl apply . Al instalar el chart, Helm se niega a
"adoptar" objetos que no llevan sus etiquetas:
invalid ownership metadata; label validation error:
missing key "app.kubernetes.io/managed-by": must be set to "Helm"

Y al etiquetarlos, aparece el segundo muro: conflicto de field management de server-side
apply, porque kubectl set image ya era dueño del campo image .
conflict with "kubectl-set" using apps/v1:
.spec.template.spec.containers[name="backend-api"].image

La forma limpia y no destructiva (no borra el PVC de MariaDB ni corta el servicio) es ceder la
propiedad explícitamente. Helm 4 lo resuelve con dos flags:
helm upgrade --install taskflow chart/taskflow -n taskflow-app \
--take-ownership \
# ignora la falta de anotaciones de Helm y adopta
--force-conflicts \
# resuelve el conflicto de SSA a favor del chart
--set image.tag=<SHA>

AlternativaPor qué no kubectl delete y recrearPierde el PVC de MariaDB y hay downtime Editar
anotaciones a mano en cada objetoFunciona, pero no resuelve el conflicto SSA --take-ownership -force-conflicts Adopta sin recrear y resuelve el conflicto
Lo didáctico. Este lab reproduce el problema que aparece *siempre* al
"helmificar" un sistema que ya corría con manifiestos. Saber que existe
--take-ownership evita el reflejo destructivo de borrar y recrear.

El tag de la imagen debe existir en el registry
helm template fija la imagen por tag. Si el tag del commit ( aa5dc97 ) no está publicado, el pod

queda en ImagePullBackOff :
Failed to pull image ".../taskflow-web:aa5dc97": not found

En un flujo real lo garantiza el CI (lab 01). En el lab, la answers.sh verifica y, si falta, construye y
publica el tag antes de instalar:
curl -s http://127.0.0.1:5000/v2/taskflow-web/tags/list | grep -q "\"$TAG\""

Además, un pod que ya cayó en ImagePullBackOff arrastra un backoff exponencial que puede
superar el --wait de Helm aunque la imagen ya esté. Por eso:
no se usa --wait de Helm: se espera con kubectl rollout status (diagnóstico
claro, recurso por recurso);
se borran los pods atascados en ImagePullBackOff para reiniciar el backoff.

--wait vs rollout status . --wait devuelve un timed out opaco.
rollout status por deployment dice cuál no llegó y permite mostrar sus

eventos. Para depurar, el segundo es infinitamente mejor.

Helm: revisión, rollback y propiedad
helm history taskflow -n taskflow-app
helm rollback taskflow 7 -n taskflow-app
helm status taskflow -n taskflow-app

# revisiones
# volver a la 7
# deployed

Cada upgrade crea una revisión inmutable: el historial es el "git log" del despliegue. rollback
reaplica una revisión anterior sin reconstruir nada.
Por qué importa. Un helm rollback de segundos es la diferencia entre un
incidente de 2 minutos y uno de 40. La answers.sh crea una revisión nueva,
hace rollback y verifica que la revisión anterior quedó activa.

GitOps: el estado deseado vive en Git
Con Helm, alguien ejecuta helm upgrade . Con GitOps, nadie lo ejecuta: se hace un commit y un
controlador (ArgoCD) reconcilia el clúster.
apiVersion: argoproj.io/v1alpha1
kind: Application
spec:
source:
repoURL: http://<gitea-ip>:3000/taskflow/taskflow-gitops-10
path: manifests
destination:
namespace: taskflow-gitops
syncPolicy:
automated:
prune: true
# borra lo que ya no está en Git
selfHeal: true
# revierte cambios hechos a mano en el clúster

ModoQuién aplicaFuente de verdad ImperativoUna persona con kubectl La memoria de esa
persona Helm (push)El CI ejecuta helm upgrade El chart + values GitOps (pull)ArgoCD vigila
GitGit
### Tres detalles que rompen el live
1. La URL del repo debe ser interna. ArgoCD corre dentro del clúster; Gitea es un contenedor
en el host. localhost:3000 o gitea:3000 no resuelven desde un pod. Hay que conectar Gitea a la
red del clúster y usar su IP:
docker network connect k3d-tf-lab taskflow-gitea-server
GITEA_IP=$(docker inspect taskflow-gitea-server \
--format '{{(index .NetworkSettings.Networks "k3d-tf-lab").IPAddress}}')
# repoURL: http://172.22.0.6:3000/taskflow/taskflow-gitops-10

2. Dos gestores sobre los mismos objetos se pelean. El release de Helm vive en taskflowapp ; si ArgoCD aplicara los mismos objetos ahí, ambos se pisarían. Por eso el GitOps despliega en

un namespace distinto ( taskflow-gitops ):
helm template taskflow chart/taskflow \
--namespace taskflow-gitops --set namespace=taskflow-gitops \
--set ingress.enabled=false

El Ingress se desactiva en el namespace de GitOps porque ya existe uno con el
host taskflow.local en taskflow-app , y Traefik no admite rutas duplicadas.

3. El Secret no viaja en Git. El chart referencia db-credentials ; la answers.sh lo crea en
taskflow-gitops antes del sync (en producción lo haría External Secrets, módulo 07).

Drift y self-heal: la prueba de que Git manda
kubectl -n taskflow-gitops scale deployment audit-worker --replicas=3
# alguien "arregló" algo a mano...

Con selfHeal: true , ArgoCD detecta que el clúster difiere de Git y lo revierte:
drift inyectado: audit-worker replicas 1 -> 3
OK: selfHeal revirtió el cambio manual (replicas=1)

Estado de la ApplicationSignificado Synced El clúster coincide con Git OutOfSync Hay diferencias
(drift o cambio pendiente de sync) Progressing Aplicando cambios Healthy Los workloads están
sanos
Sin selfHeal , el drift gana. Un cambio manual sobrevive hasta el próximo
sync. Con selfHeal , cualquier desvío se corrige solo: el clúster vuelve a ser
lo que dice Git. Es lo que hace auditable un despliegue.

Verificaciones del `answers.sh`
#Verificación 1Escenario y marca de propiedad 2 helm lint sin errores 3Renderiza ConfigMap,
Service, StatefulSet, Deployment, Ingress 4El chart no declara su propio Namespace 5 valuesprod.yaml sube backend a 3 réplicas y PVC a 5Gi 6Las imágenes del tag existen en el registry (se
publican si faltan) 7 helm upgrade --install con --take-ownership --force-conflicts 8Todo Ready
(rollout status por recurso) 9Los recursos son managed-by Helm y helm status: deployed 10 helm
rollback vuelve a la revisión anterior
Con GITOPS_LIVE=1 :
#Verificación 11Gitea alcanzable desde el clúster por su IP interna 12Manifiestos publicados en
taskflow/taskflow-gitops-10 13Secret de repo registrado en ArgoCD 14Application Synced/Healthy
15Stack de taskflow-gitops Ready (gestionado por ArgoCD) 16Drift inyectado y selfHeal lo
revierte
RESULTADO: todas las verificaciones OK

Errores comunes
SíntomaCausaSolución invalid ownership metadata Objetos creados fuera de Helm --takeownership conflict with "kubectl-set" Field manager de SSA previo --force-conflicts Namespace

... cannot be imported El chart declara su propio nsQuitarlo; usar --create-namespace
ImagePullBackOff con el tag del commitEl tag no está en el registryPublicarlo (o dejar que el
answers lo haga) --wait da timed out sin detalleBackoff de pods rotos rollout status + borrar
pods atascados ArgoCD ComparisonError URL del repo no alcanzable desde el podIP interna de
Gitea + red del clúster Application OutOfSync eternaDrift que no se aplicaRevisar
status.conditions de la Application El drift no se revierte selfHeal: false Activarlo en
syncPolicy.automated Helm y ArgoCD se peleanAmbos gestionan los mismos objetosNamespaces
separados

Para producción (lo que el lab **no** hace)
LabProducción Chart localChart versionado en un registry OCI ( helm push ) values-prod.yaml en el
repoValores por entorno desde un gestor de config Secret creado a manoExternal Secrets / Sealed
Secrets (módulo 07) selfHeal en un solo clústerArgoCD con App-of-Apps + ApplicationSets multiclúster Sync automático sin gatesSync waves, hooks y aprobación manual en prod Sin pruebas
post-deploy helm test / smoke tests en el pipeline Rollback manualRollback automático ante fallo
de health (Argo Rollouts) Sin política de retención revisionHistoryLimit y retención de imágenes

devops-taskflow · módulo 08 · 05_lab_helm_gitops

