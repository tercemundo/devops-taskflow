MÓDULO 02 · DOCKER & COMPOSE

04_docker_commit_simple
Desafío · 04_docker_commit_simple

Objetivo
Resolver el ejercicio 04_docker_commit_simple del módulo 02. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-04-commit

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Crear un contenedor y hacer cambios dentro
Opción A: Interactiva (para explorar)
docker run -it --name mi-alpine alpine:latest sh
# Dentro del contenedor:
echo "hola desde commit" > /mensaje.txt
exit

Opción B: Una sola línea (para scripts/CI)
docker run --name mi-alpine alpine:latest sh -c 'echo "hola desde commit" > /mensaje.txt'

Ambas crean un contenedor llamado mi-alpine con el archivo /mensaje.txt adentro.

Ver el contenedor (estado Exited)
docker ps -a --filter name=mi-alpine

CONTAINER ID
a1b2c3d4e5f6

IMAGE
COMMAND
alpine:latest "sh"

CREATED
10 seconds ago

STATUS
Exited (0) 5 seconds ago

NAMES
mi-alpine

Exited (0) = terminó bien (código 0).

El contenedor persiste con sus cambios hasta que lo borrás.

**Hacer commit** (crear imagen nueva)
docker commit mi-alpine mi-usuario/mi-alpine:v1

mi-alpine = nombre o ID del contenedor origen.
mi-usuario/mi-alpine:v1 = nombre de la imagen nueva (repositorio:tag).

Salida:
sha256:newhash...

La imagen nueva contiene todas las capas de alpine + una capa extra con el archivo
/mensaje.txt .

Verificar la imagen nueva
docker images mi-usuario/mi-alpine

REPOSITORY
mi-usuario/mi-alpine

TAG
v1

IMAGE ID
abc123...

CREATED
5 seconds ago

SIZE
8.1MB

El tamaño es ligeramente mayor que alpine (~7.8 MB) por la capa extra.

Probar la imagen nueva
docker run --rm mi-usuario/mi-alpine:v1 cat /mensaje.txt
# hola desde commit

¡El archivo persiste en la imagen!

Inspeccionar capas (history)
docker history mi-usuario/mi-alpine:v1
docker history alpine:latest

Verás que mi-alpine:v1 tiene una capa más al principio (la del commit).

Commit con metadata (autor, mensaje, CMD)
docker commit \
--author "Tu Nombre <tu@email.com>" \
--message "Agrega archivo mensaje.txt" \
--change 'CMD ["cat", "/mensaje.txt"]' \
mi-alpine mi-usuario/mi-alpine:v2

--author = metadato de autor.
--message = mensaje del commit (como git).
--change = instrucciones de Dockerfile para aplicar (CMD, ENTRYPOINT, ENV, EXPOSE, etc.).

Ahora la imagen v2 ejecuta el CMD por defecto:
docker run --rm mi-usuario/mi-alpine:v2
# hola desde commit

Verificaciones
#Qué compruebaCómo 1Contenedor mi-alpine existe tras correr docker ps -a --filter name=mialpine -q no vacío 2 docker commit crea imagen docker images mi-usuario/mi-alpine:v1 -q no
vacío 3Imagen nueva tiene el archivo docker run --rm mi-usuario/mi-alpine:v1 cat /mensaje.txt =
"hola desde commit" 4Commit con --change CMD ejecuta al arrancar docker run --rm miusuario/mi-alpine:v2 imprime el mensaje

Errores frecuentes
1. docker commit no guarda cambios de volúmenes → Los volúmenes ( -v ) son externos al
contenedor; commit solo captura el filesystem del contenedor (capas R/W). 2. Imagen muy
grande → Cada commit agrega una capa. Para imágenes de producción, usá Dockerfile + docker
build (multi-stage, cache, etc.). commit es para pruebas rápidas o debugging. 3. Error: No such
container → El contenedor ya fue borrado ( docker rm ). Commit antes de borrar.

Cuándo usar `docker commit` vs `Dockerfile`
CasoUsá Debug rápido, probar un cambio a mano docker commit Imagen reproducible, versionable,
para prod Dockerfile + docker build Capturar estado de un contenedor corriendo docker commit
CI/CD, builds automatizados Dockerfile

devops-taskflow · módulo 02 · 04_docker_commit_simple

