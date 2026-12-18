MÓDULO 02 · DOCKER & COMPOSE

ARG/ENV, LABEL y cache de capas
Desafío · 07_lab_build_args_labels_y_cache

Objetivo
Resolver el ejercicio ARG/ENV, LABEL y cache de capas del módulo 02. El script generador deja
el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-buildargs

Imágenes

tf-lab-build:1.2.3

Consigna
1. Construye con valores por defecto: docker build --progress=plain -t tf-lab-build:base -f
app/Dockerfile app
2. Reconstruye SIN tocar nada: debe usar la cache de todas las capas: docker build -progress=plain -t tf-lab-build:base -f app/Dockerfile app # buscar 'CACHED' en la salida
3. Tocá SOLO el código (no requirements.txt) y reconstruí: touch app/greeting.py docker build -progress=plain -t tf-lab-build:base -f app/Dockerfile app # la capa de pip debe seguir en CACHED:
eso es el orden de capas
4. Inyectá valores en el build con --build-arg (como un 'config deployment'): docker build --buildarg APP_VERSION=1.2.3 \\ --build-arg BUILD_DATE=\$(date -u +%FT%TZ) \\ -t tf-lab-build:1.2.3 -f
app/Dockerfile app
5. Verificá que los valores quedaron en LABEL y ENV: docker inspect --format '{{json
.Config.Labels}}' tf-lab-build:1.2.3 | python3 -m json.tool docker inspect --format '{{json
.Config.Env}}' tf-lab-build:1.2.3 | python3 -m json.tool docker run --rm tf-lab-build:1.2.3 #
APP_VERSION aparece (ENV); la ARG 'BASE_IMAGE' NO aparece (sólo vive en el build)
6. Mirá el historial de capas y su tamaño: docker history tf-lab-build:1.2.3 --format 'table
{{.Size}}\t{{.CreatedBy}}' --no-trunc
7. Construcción completa sin cache (para comparar tiempos): time docker build --no-cache -progress=plain -t tf-lab-build:nocache -f app/Dockerfile app
8. Buenas prácticas incluidas en este Dockerfile:
COPY requirements.txt ANTES del COPY del código => capa de dependencias cacheada
pip install con --no-cache-dir => imagen más liviana
.dockerignore para no subir basura al contexto de build
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Build inicial y caché
cd /tmp/lab-docker-buildargs
docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app
docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app
# la segunda corrida marca CACHED en todas las capas

Tocando sólo el código (no requirements.txt ), la capa de pip install sigue cacheada:
touch app/greeting.py
docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app

Clave: el COPY requirements.txt va antes del COPY del código porque las
dependencias cambian menos. Si una capa cambia, se invalidan todas las siguientes.

`ARG`: valores en tiempo de build
docker build \
--build-arg APP_VERSION=1.2.3 \
--build-arg BUILD_DATE="$(date -u +%FT%TZ)" \
-t tf-lab-build:1.2.3 -f app/Dockerfile app

ARG existe sólo durante el build (no queda en el entorno del contenedor). BASE_IMAGE permite

parametrizar la imagen base: docker build --build-arg BASE_IMAGE=python:3.11-slim ...

`ENV` y `LABEL`: lo que sí persiste
docker inspect --format '{{json .Config.Labels}}' tf-lab-build:1.2.3 | python3 -m json.tool
docker inspect --format '{{json .Config.Env}}'
tf-lab-build:1.2.3 | python3 -m json.tool
docker run --rm tf-lab-build:1.2.3
#
APP_VERSION = 1.2.3
#
APP_BUILT_AT = 2026-...

ENV APP_VERSION=${APP_VERSION} "promueve" el ARG a variable de entorno persistente.
LABEL tf.lab.version=... deja metadatos consultables sin correr la imagen.

Historial y build sin caché
docker history tf-lab-build:1.2.3 --format 'table {{.Size}}\t{{.CreatedBy}}'
time docker build --no-cache -t tf-lab-build:nocache -f app/Dockerfile app

Buenas prácticas aplicadas: dependencias antes que el código, pip --no-cache-dir , y
.dockerignore para achicar el contexto:
printf 'app/__pycache__/\n*.md\n.git\n' > .dockerignore

Verificación automática
bash 02/soluciones/07_lab_build_args_labels_y_cache.answers.sh

devops-taskflow · módulo 02 · 07_lab_build_args_labels_y_cache

