MÓDULO 02 · DOCKER & COMPOSE

docker run -e, --env-file y compose
Desafío · 06_lab_variables_entorno_e_env_file

Objetivo
Resolver el ejercicio docker run -e, --env-file y compose del módulo 02. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-env

Imágenes

alpine:3.20, tf-lab-env:1.0

Consigna
0. Construye la imagen de demostración: docker build -t tf-lab-env:1.0 -f /tmp/lab-dockerenv/app/Dockerfile /tmp/lab-docker-env/app
1. Pasa valores con -e en línea de comando: docker run --rm -e APP_ENV=production -e
LOG_LEVEL=debug tf-lab-env:1.0 docker run --rm -e APP_ENV=production alpine:3.20 printenv
APP_ENV # -e SIN valor toma la variable del entorno del HOST (si existe): MY_VAR=desde_el_host
docker run --rm -e MY_VAR alpine:3.20 printenv MY_VAR
2. Pasá muchas variables de golpe con --env-file (sin 'export', formato KEY=VAL): docker run --rm -env-file /tmp/lab-docker-env/app.env alpine:3.20 printenv | grep -E '^(APP_|DB_|LOG_)' docker run
--rm --env-file /tmp/lab-docker-env/app.env tf-lab-env:1.0
3. Verificá lo que el daemon realmente guardó (queda en la config del contenedor): CID=\$(docker
run -d --env-file /tmp/lab-docker-env/app.env alpine:3.20 sleep 300) docker inspect --format
'{{range .Config.Env}}{{println .}}{{end}}' \ $CID docker exec \ $CID printenv DB_HOST docker
rm -f \ $CID
4. Jerarquía de prelación (de menor a mayor): Dockerfile ENV < --env-file < -e < comando que
sobreescribe docker run --rm --env-file /tmp/lab-docker-env/app.env -e LOG_LEVEL=trace
alpine:3.20 printenv LOG_LEVEL # -> trace (el -e gana sobre el archivo)
5. Compose: env_file vs environment (ver compose.env.example.yaml): docker compose -f
/tmp/lab-docker-env/compose.env.example.yaml run --rm api
6. Consejo de seguridad: las -e se ven con 'docker inspect' de cualquier usuario con permiso sobre
el daemon. Para secretos usá archivos montados (volumes) o Docker/Compose Secrets.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Valores puntuales con `-e`
cd /tmp/lab-docker-env
docker build -t tf-lab-env:1.0 -f app/Dockerfile app
docker run --rm -e APP_ENV=production -e LOG_LEVEL=debug tf-lab-env:1.0
docker run --rm -e APP_ENV=production alpine:3.20 printenv APP_ENV

-e sin valor toma la variable del entorno del host:
MY_VAR=desde_el_host docker run --rm -e MY_VAR alpine:3.20 printenv MY_VAR
# desde_el_host

Muchas variables con `--env-file`
Formato CLAVE=valor , una por línea, sin export (comentarios con # ):
cat app.env
docker run --rm --env-file app.env tf-lab-env:1.0

Qué guarda realmente el daemon
Las variables quedan en la configuración del contenedor (visibles con inspect ):
CID=$(docker run -d --env-file app.env alpine:3.20 sleep 300)
docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$CID"
docker exec "$CID" printenv DB_HOST
docker rm -f "$CID"

Precedencia (de menor a mayor)
ENV del Dockerfile → --env-file → -e → valor fijado dentro del proceso.
docker run --rm --env-file app.env alpine:3.20 printenv LOG_LEVEL
# info
(del archivo)
docker run --rm --env-file app.env -e LOG_LEVEL=trace alpine:3.20 printenv LOG_LEVEL
# trace (el -e pisa al archivo)

En Compose ocurre lo mismo: environment: tiene prioridad sobre env_file: (ver
compose.env.example.yaml ):
docker compose -f compose.env.example.yaml run --rm api
# APP_ENV=production (environment) aunque app.env diga staging
docker compose -f compose.env.example.yaml down -v

Seguridad
Cualquier usuario con acceso al daemon ve las -e con docker inspect .
Los ENV del Dockerfile quedan en la imagen ( docker history ).
Para secretos: archivos montados ( -v secreto:/run/secreto:ro ), Docker/Compose
Secrets o un gestor (Vault, SSM…). Nunca --build-arg con secretos.

Verificación automática
bash 02/soluciones/06_lab_variables_entorno_e_env_file.answers.sh

devops-taskflow · módulo 02 · 06_lab_variables_entorno_e_env_file

