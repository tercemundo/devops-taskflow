MÓDULO 06 · HELM Y GITOPS

02_lab_helm_dependencias_hooks_y_test
Desafío · 02_lab_helm_dependencias_hooks_y_test

Objetivo
Resolver el ejercicio 02_lab_helm_dependencias_hooks_y_test del módulo 06. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-helm-deps

Namespace

taskflow-helm-deps

Imágenes

busybox:1.36

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Chart paraguas + subchart local
parent/
# chart raíz (umbrella)
├── Chart.yaml
# dependencies: db (file://charts/db)
├── Chart.lock
# generado por dependency build
├── values.yaml
# api.* + db.*
├── charts/
│
├── db/
# subchart en fuente
│
│
├── Chart.yaml
│
│
├── values.yaml
│
│
└── templates/{secret,service,_helpers}.yaml
│
└── db-0.1.0.tgz
# empaquetado por dependency build
├── templates/
│
├── deployment.yaml
│
├── hook-pre-install.yaml
│
├── hook-post-install.yaml
│
└── tests/test-connection.yaml
└── state/
# salidas de las verificaciones

parent/Chart.yaml :
dependencies:
- name: db
version: 0.1.0
repository: "file://charts/db"

# LOCAL: no requiere red ni repo

file:// es clave. Un repository: https://... obliga a tener red y un
helm repo add . Con file:// la dependencia vive en el repo del lab y
helm dependency build funciona offline. Es el patrón habitual para

subcharts compartidos dentro de la misma organización.

`dependency list` → `build` → `Chart.lock`
cd /tmp/lab-infra-helm-deps
helm dependency list parent/

NAME
db

VERSION
0.1.0

REPOSITORY
file://charts/db

helm dependency build parent/
# o, para recalcular el lock:
helm dependency update parent/

Saving 1 charts
Deleting outdated charts

parent/Chart.lock :

STATUS
unpacked

# usa Chart.lock (reproducible)

dependencies:
- name: db
repository: file://charts/db
version: 0.1.0
digest: sha256:b1e0ef71...
generated: "2026-12-05T01:05:21-03:00"

ComandoQué haceCuándo usarlo dependency list Sólo muestra el estadoDiagnóstico dependency
build Instala exactamente lo que dice Chart.lock CI (reproducible) dependency update Recalcula
versiones y regenera Chart.lock Tras cambiar versiones
En CI usá build , no update . build respeta el lock: misma entrada,
mismo resultado. update puede traerte una versión nueva sin que te des
cuenta. Commiteá Chart.lock .

Propagación de values al subchart
parent/values.yaml :
api:
replicaCount: 1
db:
# la CLAVE es el nombre del subchart
dbName: taskflow
dbPassword: "placeholder-cambiame"

Reglas:
En el padre, los values de un subchart van **anidados bajo el nombre del
subchart** ( db: ).
El subchart los ve como sus values de primer nivel ( {{ .Values.dbName }} ).
--set db.dbName=otra desde la CLI funciona igual (precedencia máxima).

El subchart sí tiene su propio values.yaml con defaults: el padre sólo
sobreescribe lo que declara.
helm template demo parent/ --namespace taskflow-helm-deps | grep -A2 'DB_HOST'

- name: DB_HOST
value: demo-db

# nombre del Service del subchart, prefijado por el release

El nombre no se hereda solo. El Service del subchart se llama
{{ .Release.Name }}-db , no db . Por eso el Deployment del padre usa
demo-db : si pusieras db a mano, el DNS fallaría.

Hooks: cuándo corre cada cosa
metadata:
annotations:
"helm.sh/hook": pre-install,pre-upgrade
"helm.sh/hook-weight": "-5"
"helm.sh/hook-delete-policy": before-hook-creation

HookCuándo correEjemplo del lab pre-install / pre-upgrade Antes de crear/actualizar
recursosConfigMap con "migraciones previas" post-install / post-upgrade Después de crear
todos los recursosJob de smoke test test Sólo con helm test Pod que valida el subchart pre-delete
/ post-delete Al desinstalarBackup antes de borrar
hook-weight : orden entre hooks del mismo tipo. Menor = antes ( -5 corre antes que 5 ).
hook-delete-policy :

ValorQué hace before-hook-creation Borra el hook anterior antes de crear el nuevo (evita
colisiones en upgrades) hook-succeeded Borra el recurso si terminó bien hook-failed Borra el
recurso si falló
Los hooks NO son parte del release. No aparecen en helm get manifest ,
no los revierte helm rollback y no se borran con helm uninstall si usás
hook-succeeded / hook-failed . Usá before-hook-creation para no acumular

Jobs fallidos en cada upgrade.

Orden real observado en el helm install :
1. hook pre-install (weight -5)
2. Secret del subchart
3. Service del subchart
4. Deployment del padre
5. hook post-install (weight 5)

→ ConfigMap demo-taskflow-umbrella-preinstall
→ demo-db
→ demo-db
→ demo-taskflow-umbrella-api
→ Job ...-postinstall → Complete

`helm test`
helm test demo -n taskflow-helm-deps

TEST SUITE:
demo-taskflow-umbrella-test-connection
Last Started:
...
Last Completed: ...
Phase:
Succeeded

Logs del pod de test:
Comprobando el Service del subchart: demo-db.taskflow-helm-deps.svc.cluster.local
Comprobando la DB configurada: taskflow
OK: subchart y valores propagados correctamente

Detalles que hacen fallar este test si te equivocás:
ErrorCausa Phase: Failed con NXDOMAIN Buscaste db en vez de <release>-db Phase: Failed tras
cambiar la plantilla helm test usa el manifiesto guardado en la revisión: hay que helm upgrade

primero pod not ready El Pod de test corre como hook: no espera a que haya endpoints
Trampa real que encontramos: helm test ejecuta el manifiesto de la
revisión desplegada, no el chart del disco. Si editás
templates/tests/* y corrés helm test sin upgrade , sigue usando la

versión vieja. Por eso el .answers.sh hace helm upgrade antes del test.

Validación con las respuestas
bash 06/scripts/02_lab_helm_dependencias_hooks_y_test.sh
REQUIRE_HELM=1 \
bash 06/soluciones/02_lab_helm_dependencias_hooks_y_test.answers.sh

RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario, helm, kubectl, cluster 1Dependencia file:// , subchart con values
propio, Chart.lock con digest, .tgz empaquetado 2Lint 0 failed; render con Secret/Service del
subchart, prefijo demo-db , hooks con pesos -5/5 3Install; ConfigMap del pre-install, Secret y Service
del subchart, Job post-install Complete 4 helm test exit 0, Phase Succeeded , FQDN resuelto y
dbName propagado 5Alcance: todo en taskflow-helm-deps , monitoring y kube-system intactos, sin
secretos reales
Corridas verificadas: 3 seguidas + ciclo frío + tras cleanup.

Errores comunes
ProblemaCausaSolución found in Chart.yaml, but missing in charts/ directory No corriste
dependency build helm dependency build parent/ Chart.lock is out of sync Cambiaste
Chart.yaml helm dependency update parent/ values del subchart vacíosClave sin el nombre del
subchartAnidar bajo db: DNS NXDOMAIN Usaste db en vez de <release>-db Prefijar con
.Release.Name Hooks se acumulanFalta hook-delete-policy before-hook-creation helm test no
refleja cambiosUsa el manifiesto de la revisión helm upgrade y después helm test Hooks no se
revierten con rollbackLos hooks no son parte del releaseReinstalar limpio si hace falta

devops-taskflow · módulo 06 · 02_lab_helm_dependencias_hooks_y_test

