MÓDULO 02 · DOCKER & COMPOSE

Redes Internas y Healthchecks en Compose
Desafío · 03_lab_redes_aisladas_compose

Objetivo
Resolver el ejercicio Redes Internas y Healthchecks en Compose del módulo 02. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-redes

Imágenes

mariadb:11.4, python:3.12-slim

Consigna
1. Ejecuta 'docker compose -f compose.broken.yaml up' y observa como 'api' falla porque intenta
conectarse antes de que MariaDB inicialice.
2. Crea 'compose.fixed.yaml' aplicando buenas practicas:
Elimina 'ports: 3306:3306' de 'db'.
Crea dos redes: 'frontend-net' y 'backend-net' (con internal: true).
Conecta 'db' solo a 'backend-net' y 'api' a ambas redes.
Agrega healthcheck a 'db' (healthcheck.sh --connect --innodb_initialized) y usa 'depends_on: db:
condition: service_healthy' en 'api'.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — reproducir el fallo
docker compose -f compose.broken.yaml up

Salida esperada (intercalada, orden no determinista):
db-1
api-1
api-1
api-1
db-1

| 2026-11-30 ... [Note] Server socket created on TCP/IP port 0.0.0.0
| python -c '... create_connection(("db",3306),2) ...'
| ConnectionRefusedError: [Errno 111] Connection refused
| exited with code 1
| 2026-11-30 ... [Note] Ready for connections.

Diagnóstico: depends_on: - db solo espera a que el contenedor se cree y lance su proceso
principal (PID 1). No espera a que MariaDB acepte conexiones. Ese es el race condition.
docker compose -f compose.broken.yaml down

Segundo problema (de seguridad): ports: "3306:3306" publica MariaDB en 0.0.0.0:3306 de
tu host: cualquier proceso local (o red externa, si hay firewall abierto) puede conectarse y,
además, con MARIADB_ROOT_PASSWORD=rootsecret .

Paso 2 — crear `compose.fixed.yaml`
cat > compose.fixed.yaml <<'EOF'
name: taskflow-redes
services:
db:
image: mariadb:11.4
environment:
MARIADB_ROOT_PASSWORD: rootsecret
MARIADB_DATABASE: taskflow
#
SIN "ports": la DB no se publica en el host; sólo alcanzable en backend-net
networks:
- backend-net
#
sólo la red interna
volumes:
- db_data:/var/lib/mysql
healthcheck:
#
healthcheck real de MariaDB (script oficial de la imagen)
test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
interval: 5s
timeout: 5s
retries: 12
start_period: 30s
# le damos tiempo a inicializar el InnoDB + init SQL

✅

✅

✅

api:
image: python:3.12-slim
command:
- sh
- -c
- |
python -c 'import socket; s=socket.create_connection(("db", 3306), 2); print("DB
CONECTADA OK", flush=True)' &&
sleep 3600
depends_on:
db:
condition: service_healthy
#
espera el healthcheck, no el proceso
networks:
- backend-net
#
habla con la DB
- frontend-net
#
expone la API hacia afuera
ports:
- "8080:8000"
# la única puerta pública, y de la API (ajustá el puerto real)

✅
✅

networks:
frontend-net: {}
backend-net:
internal: true

#

✅

✅ sin salida a Internet ni hacia el host

volumes:
db_data:
EOF

Nota sobre ports del api : como la imagen corre python -c ... sleep sin
servidor HTTP, la línea ports es orientativa. Lo importante del lab es que
la DB no tenga ports .

Paso 3 — levantar la versión corregida
docker compose -f compose.fixed.yaml up -d
docker compose -f compose.fixed.yaml ps

Estado esperado:

NAME
STATUS
taskflow-redes-db-1
Up (healthy)
taskflow-redes-api-1
Up

...
← healthcheck OK
← sólo arrancó después

Verificar que api arrancó después de que db estuviera sano:
docker compose -f compose.fixed.yaml logs api | grep "DB CONECTADA OK"
docker inspect taskflow-redes-db-1 --format 'Health: {{.State.Health.Status}}
({{.State.Health.Log}})'
docker compose -f compose.fixed.yaml logs -f db --since 10m | grep -i 'ready for connections'

Detalle del healthcheck (muestra las últimas 3 corridas):
docker inspect taskflow-redes-db-1 --format '{{json .State.Health}}' | python3 -m json.tool

Paso 4 — demostrar el aislamiento de redes
docker network ls | grep -E 'frontend|backend'

Más explícito:
docker network inspect taskflow-redes_backend-net \
--format '{{range .Containers}}contenedor: {{.Name}}
# → db-1 y api-1

ip: {{.IPv4Address}}{{"\n"}}{{end}}'

docker network inspect taskflow-redes_frontend-net \
--format '{{range .Containers}}contenedor: {{.Name}}
# → sólo api-1

ip: {{.IPv4Address}}{{"\n"}}{{end}}'

### Prueba negativa: un contenedor sólo en frontend-net NO llega a la DB
docker run --rm --network taskflow-redes_frontend-net python:3.12-slim \
python -c 'import socket; socket.create_connection(("db",3306),3)' \
&& echo "FALLO DE AISLAMIENTO" \
|| echo "OK: la DB NO es alcanzable desde frontend-net (NameResolution/Conexión rechazada)"

### Prueba positiva: desde backend-net sí
docker run --rm --network taskflow-redes_backend-net python:3.12-slim \
python -c 'import socket; s=socket.create_connection(("db",3306),5); print("OK: conecta desde
backend-net")'

### Prueba de que NO se publica en el host
ss -ltn | grep 3306 || echo "OK: 3306 NO escucha en el host"
docker ps --format '{{.Names}}\t{{.Ports}}'
# → db no debe mostrar 0.0.0.0:3306->3306/tcp

Verificación final de la consigna
docker compose -f compose.fixed.yaml config --services
grep -nE 'internal|service_healthy|healthcheck|ports' compose.fixed.yaml

Checklist:
[x] ports: 3306:3306 eliminado de db

[x] Dos redes: frontend-net y backend-net ( internal: true )
[x] db sólo en backend-net
[x] api en ambas redes
[x] healthcheck con healthcheck.sh --connect --innodb_initialized
[x] depends_on.condition: service_healthy

Errores comunes
ProblemaCausaSolución healthy nunca llega start_period muy corto para InnoDBSubí
start_period: 30s y retries: 12 service_healthy desconocidoVersión vieja de ComposeDocker
Compose v2 (plugin docker compose , con espacio) api resuelve db pero no conectaContenedores
en redes distintasAmbos deben compartir backend-net Desde el host no llego a db Quitaste ports
(esperado)Usá una red o un túnel SSH si necesitás acceso internal: true rompe apt / pip La red
interna no tiene salida a InternetNecesitás una red backend-net + otra con NAT para descargas
Conflictos de contenedores al re-correrContenedores previos vivos docker compose -f
compose.fixed.yaml down -v

devops-taskflow · módulo 02 · 03_lab_redes_aisladas_compose

