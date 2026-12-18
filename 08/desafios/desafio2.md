MÓDULO 08 · PROYECTO INTEGRADOR

02_lab_build_push_registry
Desafío · 02_lab_build_push_registry

Objetivo
Resolver el ejercicio 02_lab_build_push_registry del módulo 08. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-app-build

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Por qué un tag inmutable
Un tag es una etiqueta móvil: taskflow-api:latest hoy puede ser el commit a1b2c3 y mañana
d4e5f6 . Si el clúster corre latest , no hay forma de saber qué código tiene desplegado —ni de
volver atrás con certeza—.
git commit ──► docker build -t registry/taskflow-api:<SHA> ──► push
│
└── el tag ES el SHA: tag y código son 1:1

EstrategiaQué garantiza latest Nada. Dos builds distintos comparten nombre. v1.2.0
(semver)Orden, pero puede repuntarse a otro commit. <SHA del commit> Trazabilidad total: el tag
identifica el código. <digest sha256:...> Inmutable de verdad: un tag puede moverse, un digest
no.
Tag por SHA vs digest. El tag por SHA es legible y trazable; el digest es
la identidad criptográfica real. En el answers.sh se verifica ambos: el
tag existe y el registry devuelve un digest para él.

Construir: tres imágenes, un solo comando
TAG="$(git -C /home/devops/devops-taskflow rev-parse --short HEAD)"
docker build -t 127.0.0.1:5000/taskflow-api:$TAG
app/backend-api
docker build -t 127.0.0.1:5000/taskflow-audit:$TAG app/audit-worker
docker build -t 127.0.0.1:5000/taskflow-web:$TAG
app/frontend

ImagenBaseTécnicaTamaño aprox. taskflow-api python:3.12-slim multi-stage + venv~75 MB
taskflow-audit python:3.12-slim multi-stage + venv~63 MB taskflow-web node:20 →
nginx:alpine multi-stage SPA~20 MB
Por qué multi-stage. El frontend compila con Node pero no lleva Node
al runtime: la segunda etapa copia sólo dist/ a nginx. Los servicios Python
instalan dependencias en un venv aislado que se copia tal cual, y el
contenedor final corre con un usuario sin privilegios ( UID 1001 ).

Publicar y verificar el digest
docker push 127.0.0.1:5000/taskflow-api:$TAG
curl -s http://127.0.0.1:5000/v2/taskflow-api/tags/list
# {"name":"taskflow-api","tags":["4e42f0f","1.0.0"]}

El digest se pide al registry, no al daemon local:

curl -s -D - -o /dev/null \
-H 'Accept:
application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.v2+json' \
http://127.0.0.1:5000/v2/taskflow-api/manifests/$TAG \
| grep -i docker-content-digest
# Docker-Content-Digest: sha256:8e2143ee...

Detalle que costó un 404. Docker moderno publica la imagen como **OCI
index** (manifest list). Si se pide sólo el Accept de Docker v2, el registry
responde:
404 MANIFEST_UNKNOWN: OCI index found, but accept header does not support OCI indexes .

Hay que ofrecer también el Accept de OCI index. Un curl que "antes
funcionaba" falla cuando cambia el formato de manifest: siempre conviene
incluir los tres Accept en la lista.

El pull real, no sólo el push
Publicar no garantiza que la imagen se pueda bajar. El answers.sh borra la copia local y vuelve a
bajarla del registry:
docker rmi 127.0.0.1:5000/taskflow-audit:$TAG
docker pull 127.0.0.1:5000/taskflow-audit:$TAG

# debe funcionar

Por qué importa. En el lab 03 el clúster baja la imagen desde el registry.
Si el push dejó capas incompletas o el registry no las sirve, el push
"exitoso" esconde un ImagePullBackOff futuro. Probar el pull cierra el
círculo antes de desplegar.

Y se comprueba que el contenedor arranca y responde:
docker run -d registry/taskflow-audit:$TAG

→

GET /health/live

→

{"status":"ok"}

Reproducibilidad: por qué el digest cambia
Se reconstruye la misma imagen y se compara el digest. Casi siempre cambia:
AVISO: el digest cambió entre builds (esperado sin BuildKit reproducible)

La razón es que Docker escribe CreatedAt en cada capa. Dos builds del mismo código en segundos
distintos generan capas con timestamps distintos. La reproducibilidad bit-a-bit requiere
SOURCE_DATE_EPOCH y BuildKit con rewrite-timestamp :

# syntax=docker/dockerfile:1.7
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/root/.cache ...

Lo que sí importa acá. El digest estable por push (mientras no se
reconstruya) es lo que el clúster baja consistentemente. La reproducibilidad
bit-a-bit es un objetivo extra, no un requisito del lab.

Verificaciones del `answers.sh`
#Verificación 1Escenario y marca de propiedad 2Registry responde en 127.0.0.1:5000 3Las 3
imágenes se construyen y publican 4El tag (SHA) aparece en tags/list de los 3 repos 5El registry
devuelve digest para cada tag 6Reproducibilidad: reporta si el digest cambió (informativo) 7Pull
real: se borra local y se baja del registry 8El contenedor arranca y responde /health/live
9Tamaño de cada imagen
RESULTADO: todas las verificaciones OK

Tamaños: qué mirar
taskflow-api:
75 MB
taskflow-audit: 63 MB
taskflow-web:
20 MB

← la más chica: nginx alpine + estáticos

SeñalQué significa api > audit api arrastra pymysql , cryptography , sqlalchemy web ~20 MBNode
no está en el runtime: sólo dist/ + nginx Una imagen de >1 GBSe copió node_modules / .venv al
contexto (falta .dockerignore )
Por eso cada servicio tiene su .dockerignore : sin él, node_modules/ o __pycache__/ viajan al build y
la imagen engorda sin motivo.

Errores comunes
SíntomaCausaSolución 404 MANIFEST_UNKNOWN: OCI index... Falta el Accept de OCI indexIncluir los
tres Accept denied: requested access to the resource El ref no incluye el registryUsar
127.0.0.1:5000/... connect: connection refused al pushEl registry no está arribaLevantar el stack
del módulo 04 Imagen de 1 GBFalta .dockerignore Excluir node_modules , .venv , dist El
contenedor no respondeLa app no escucha en 0.0.0.0 uvicorn --host 0.0.0.0 El digest cambia
entre buildsTimestamps de capaEsperado; usar BuildKit reproducible si se necesita

Para producción (lo que el lab **no** hace)
LabProducción Registry local sin authRegistry con auth, TLS y escaneo de vulnerabilidades Push
manualEl CI (lab 01) construye y empuja en cada merge Sin firmaImágenes firmadas (cosign) +
verificación en el admission Sin escaneo trivy / grype en el pipeline, falla ante CVEs críticas Un
solo tagTags inmutables + retención + GC programado linux/amd64 Multi-arch ( buildx ) si hay
nodos de otra arquitectura
devops-taskflow · módulo 08 · 02_lab_build_push_registry

