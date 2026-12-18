MÓDULO 02 · DOCKER & COMPOSE

02_borrar_imagen_cache
Desafío · 02_borrar_imagen_cache

Objetivo
Resolver el ejercicio 02_borrar_imagen_cache del módulo 02. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-02-borrar

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Verificar que la imagen está
docker images alpine:latest

Debe mostrar algo como:
REPOSITORY
alpine

TAG
latest

IMAGE ID
a1b2c3d4e5f6

CREATED
2 weeks ago

SIZE
7.8MB

Borrar por tag (la forma común)
docker rmi alpine:latest

Salida:
Untagged: alpine:latest
Untagged: alpine@sha256:...
Deleted: sha256:a1b2c3d4e5f6...
Deleted: sha256:...

Untagged = se quita la etiqueta (tag) del repositorio local.
Deleted = se borran las capas que ya no son referenciadas por ninguna otra imagen.

Si otra imagen usa las mismas capas (p.ej. mi-imagen:latest basada en alpine ), esas capas no se
borran — Docker usa reference counting.

Verificar que se borró
docker images alpine:latest
# (salida vacía)

Volver a bajar (para probar que se re-descarga)
docker pull alpine:latest
docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"

Borrar por IMAGE ID (forma alternativa)
A veces no tenés tag (imagen "dangling" o sin nombre):
# 1. Bajala de nuevo
docker pull alpine:latest
# 2. Averiguá el ID (solo el ID, sin tag)
docker images -q alpine:latest
# a1b2c3d4e5f6
# 3. Borrala por ID
docker rmi a1b2c3d4e5f6

Ojo: Si la imagen tiene múltiples tags, docker rmi <ID> borra todos los tags que apuntan a ese ID.

Verificaciones
#Qué compruebaCómo 1 docker rmi alpine:latest borra el tag docker images alpine:latest -q
vacío 2 docker pull vuelve a descargar docker images alpine:latest -q no vacío 3Borrar por ID
funciona docker rmi <ID> + verificación 4 docker image prune -f no fallaexit code 0

Errores frecuentes
1. Error response from daemon: conflict: unable to delete... → Hay un contenedor (aunque esté
parado) usando la imagen. Borrá el contenedor primero: docker rm <contenedor> . 2. image is
referenced in multiple repositories → La imagen tiene varios tags. Usá docker rmi <ID> para
borrar todos, o borrá cada tag uno a uno. 3. Borraste alpine:latest y ahora otros labs fallan
→ alpine es imagen base común. En estos labs usamos cleanup que no la borra, pero en la
práctica no borres imágenes base que usan otros proyectos.

devops-taskflow · módulo 02 · 02_borrar_imagen_cache

