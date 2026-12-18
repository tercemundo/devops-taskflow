MÓDULO 06 · HELM Y GITOPS

01_lab_helm_chart_lint_template_install_rollback
Desafío · 01_lab_helm_chart_lint_template_install_rollback

Objetivo
Resolver el ejercicio 01_lab_helm_chart_lint_template_install_rollback del módulo 06. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-helm

Namespace

taskflow-helm

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Estructura del chart
chart/
├── Chart.yaml
├── values.yaml
├── templates/
│
├── _helpers.tpl
│
├── configmap.yaml
│
├── deployment.yaml
│
├── service.yaml
│
└── NOTES.txt
└── values-prod.yaml

# apiVersion: v2, name, version, appVersion
# valores por defecto
# name / fullname / labels / selectorLabels

# overrides para el upgrade

Chart.yaml :
apiVersion: v2
name: taskflow-app
type: application
version: 0.1.0
appVersion: "1.0.0"

# versión del CHART
# versión de la APP (distinta cosa)

version ≠ appVersion . version versiona el paquete (lo que cambia

cuando tocás las plantillas); appVersion describe la aplicación desplegada.
Confundirlos es el error clásico: cambiás el tag de la imagen y no subís
version , y Helm cree que el chart es el mismo.

Los helpers y por qué el selector es estable
templates/_helpers.tpl :
{{- define "taskflow-app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "taskflow-app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

✅
❌

✅

Label¿Va en el selector?Por qué app.kubernetes.io/name Identifica la app: estable
app.kubernetes.io/instance
Distingue releases del mismo chart
app.kubernetes.io/version
Inmutable: cambiarlo rompe el upgrade helm.sh/chart
cada versión del chart

❌Cambia con

El selector de un Deployment es inmutable después de crearlo. Si metés la versión en el selector, el
helm upgrade falla con:
Error: UPGRADE FAILED: cannot patch "..." with kind Deployment:
field is immutable

Por eso labels (completo) va en metadata.labels y selectorLabels (mínimo) va en el selector y en
las labels del pod.

Lint y render: sin tocar el cluster
cd /tmp/lab-infra-helm
helm lint chart/

==> Linting chart/
[INFO] Chart.yaml: icon is recommended
1 chart(s) linted, 0 chart(s) failed

[INFO] no es error. helm lint verifica: YAML válido, Chart.yaml completo, plantillas que renderizan,
values coherentes, y buenas prácticas.
# Render completo (lo que se aplicaría), sin instalar nada
helm template demo chart/ --namespace taskflow-helm
# Precedencia de valores: --set gana sobre values.yaml
helm template demo chart/ --namespace taskflow-helm --set replicaCount=3 \
| grep -A1 'replicas:'
#
replicas: 3
# Un archivo de values gana sobre values.yaml y pierde contra --set
helm template demo chart/ --namespace taskflow-helm -f values-prod.yaml \
| grep -E 'image:|FEATURE_FLAG'
#
image: "nginx:1.27-alpine"
#
FEATURE_FLAG: "true"

Precedencia (menor → mayor): values.yaml → -f (el último gana) → --set .
helm template es el terraform plan de Helm: te muestra el manifiesto final

sin crear nada. Usalo siempre antes de instalar en un cluster real.

El checksum del ConfigMap: rollouts por cambio de configuración
annotations:
checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}

El Deployment no se reinicia solo cuando cambia el ConfigMap . Metiendo el hash del ConfigMap en
una annotation del pod template, cualquier cambio de configuración altera el hash ⇒ cambia el pod
template ⇒ nuevo rollout. Es el patrón estándar para que helm upgrade aplique cambios de config.

Install, upgrade y rollback
helm install demo chart/ --namespace taskflow-helm --create-namespace

STATUS: deployed
REVISION: 1

helm upgrade demo chart/ -n taskflow-helm -f values-prod.yaml
helm history demo -n taskflow-helm

REVISION
1
2

STATUS
superseded
deployed

CHART
taskflow-app-0.1.0
taskflow-app-0.1.0

Efecto del upgrade (valores reales):

DESCRIPTION
Install complete
Upgrade complete

CampoRevisión 1Revisión 2 réplicas12 imagen nginx:1.25-alpine nginx:1.27-alpine
LOG_LEVEL info warn FEATURE_FLAG false true
helm rollback demo 1 -n taskflow-helm

Rollback was a success! Happy Helming!

REVISION
1
2
3

STATUS
superseded
superseded
deployed

DESCRIPTION
Install complete
Upgrade complete
Rollback to 1

Todo vuelve: 1 réplica, nginx:1.25-alpine , FEATURE_FLAG=false .
Rollback no borra la revisión mala. Crea una revisión nueva (3) con el
contenido de la 1. El historial es append-only: por eso podés volver a subir
con otro rollback a la 2.

### Historias y rollback
helm history demo -n taskflow-helm
helm get values demo -n taskflow-helm
helm get values demo -n taskflow-helm -r 1
helm rollback demo 0 -n taskflow-helm

# todas las revisiones
# values de la revisión actual
# values de una revisión vieja
# 0 = revisión anterior

Validación con las respuestas
bash 06/scripts/01_lab_helm_chart_lint_template_install_rollback.sh
REQUIRE_HELM=1 \
bash 06/soluciones/01_lab_helm_chart_lint_template_install_rollback.answers.sh

RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario, helm, kubectl y cluster accesible 1 Chart.yaml , values.yaml , helpers,
selector sin versión, checksum del ConfigMap, targetPort 2 lint 0 failed; render con
Deployment/Service/ConfigMap; precedencia de --set y -f 3Install en taskflow-helm , revisión 1,
pod Running 4Upgrade a revisión 2: 2 réplicas, 1.27-alpine , FEATURE_FLAG=true 5Rollback: 3
revisiones, vuelve a 1 réplica, 1.25-alpine , FEATURE_FLAG=false 6Release sólo en taskflow-helm ,
monitoring intacto, sin secretos en el chart
Es re-ejecutable: si el release existe, lo desinstala y reinstala.

Errores comunes
ProblemaCausaSolución field is immutable en el selectorPusiste la versión en selectorLabels Dejá
sólo name + instance Error: INSTALLATION FAILED: cannot re-use a name El release ya existe helm
uninstall o helm upgrade --install rendered manifests contain a resource that already exists El
release quedó a medias helm uninstall -n <ns> y reinstalar Los pods no se reinician al cambiar
configFalta el checksumUsá checksum/config como en el chart values-prod.yaml no aplicaOlvidaste f helm upgrade ... -f values-prod.yaml --set no pisa el archivoOrden de precedencia --set va
último; es el de mayor prioridad helm lint marca icon is recommended Sólo informativoIgnorar
[INFO]

devops-taskflow · módulo 06 · 01_lab_helm_chart_lint_template_install_rollback

