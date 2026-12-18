MÓDULO 02 · DOCKER & COMPOSE

03_mysql_error_logs
Desafío · 03_mysql_error_logs

Objetivo
Resolver el ejercicio 03_mysql_error_logs del módulo 02. El script generador deja el escenario
armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-03-mysql

Imágenes

mysql:8.0

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Correr MySQL SIN parámetros (va a fallar)
docker run -d --name mysql-mal mysql:8.0

-d = detached (segundo plano).
--name mysql-mal = nombre para encontrarlo fácil.

Ver el estado: va a estar "Exited" o "Restarting"
docker ps -a --filter name=mysql-mal

Salida típica:
CONTAINER ID
IMAGE
PORTS
NAMES
a1b2c3d4e5f6
mysql:8.0
mysql-mal

COMMAND

CREATED

STATUS

"docker-entrypoint.s…"

5 seconds ago

Exited (1) 3 seconds ago

Exited (1) = código de salida 1 = error.

MySQL requiere MYSQL_ROOT_PASSWORD (o MYSQL_ALLOW_EMPTY_PASSWORD=yes ).

**Ver los logs de error** (clave del ejercicio)
docker logs mysql-mal

Salida (lo importante):
error: database is uninitialized and password option is not specified
You need to specify one of MYSQL_ROOT_PASSWORD, MYSQL_ALLOW_EMPTY_PASSWORD or
MYSQL_RANDOM_ROOT_PASSWORD

docker logs muestra lo que el contenedor escribió a stdout/stderr. Es la forma estándar de
debuggear contenedores fallidos.

Otras opciones útiles:
docker logs --tail 20 mysql-mal
docker logs -f mysql-mal
docker logs --since 10s mysql-mal
docker logs -t mysql-mal

# últimas 20 líneas
# follow (como tail -f)
# últimos 10 segundos
# con timestamps

Borrar el contenedor fallido
docker rm -f mysql-mal

-f = force (lo mata si está corriendo y lo borra).

Correr MySQL BIEN (con variables requeridas)
docker run -d \
--name mysql-bien \
-e MYSQL_ROOT_PASSWORD=rootpass \
-e MYSQL_DATABASE=testdb \
-e MYSQL_USER=devops \
-e MYSQL_PASSWORD=devpass \
mysql:8.0

Variables clave de la imagen oficial mysql :
VariableQué haceObligatoria MYSQL_ROOT_PASSWORD Password del usuario root Sí (o
MYSQL_ALLOW_EMPTY_PASSWORD=yes ) MYSQL_DATABASE Crea esta BD al iniciarNo MYSQL_USER Crea este
usuarioNo MYSQL_PASSWORD Password para MYSQL_USER Si usás MYSQL_USER

Verificar que está sano
# Estado
docker ps --filter name=mysql-bien
# Logs (debería decir "ready for connections")
docker logs mysql-bien | tail -5

Salida esperada:
mysqld: ready for connections.
Version: '8.0.x' socket: '/var/run/mysqld/mysqld.sock'

port: 3306

MySQL Community Server

Probar conexión desde otro contenedor (cliente MySQL)
docker run --rm --link mysql-bien:mysql mysql:8.0 \
mysql -hmysql -udevops -pdevpass -e "SELECT 1;"

--link mysql-bien:mysql = hace que mysql resuelva al contenedor mysql-bien (red legacy, simple

para tests).
-hmysql = host mysql (el alias del link).
-udevops -pdevpass = usuario/creado arriba.
-e "SELECT 1;" = query de prueba.

Salida:
mysql: [Warning] Using a password on the command line interface can be insecure.
+---+
| 1 |
+---+
| 1 |
+---+

Verificaciones
#Qué compruebaCómo 1Contenedor sin vars falla con exit code ≠ 0 docker inspect mysql-mal -format '{{.State.ExitCode}}' = "1" 2 docker logs muestra error de password`docker logs mysqlmal 2>&1grep -i "password"` 3Contenedor bien queda "Up" docker ps --filter name=mysql-bien -format '{{.Status}}' empieza con "Up" 4Logs dicen "ready for connections"`docker logs mysqlbiengrep -q "ready for connections"` 5Cliente MySQL conecta y query OK docker run --rm --link
mysql-bien:mysql mysql:8.0 mysql -hmysql -udevops -pdevpass -e "SELECT 1;"

Errores frecuentes
1. Access denied for user 'root'@'localhost' → No coinciden las passwords. Verificá que
MYSQL_ROOT_PASSWORD sea la misma que usás al conectar. 2. Can't connect to MySQL server on
'mysql' → El contenedor MySQL no está listo aún. Esperá unos segundos o usá healthcheck /
dockerize / script de espera. 3. --link no funciona en redes user-defined → --link solo
funciona en la red bridge por defecto. En redes custom, usá el nombre del contenedor
directamente (DNS interno de Docker).

devops-taskflow · módulo 02 · 03_mysql_error_logs

