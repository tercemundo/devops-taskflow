MÓDULO 02 · DOCKER & COMPOSE

Volumenes Nombrados, Bind Mounts y Backup
Desafío · 01_lab_volumenes_y_persistencia

Objetivo
Resolver el ejercicio Volumenes Nombrados, Bind Mounts y Backup del módulo 02. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-volumenes

Consigna
1. Crea un volumen nombrado: docker volume create mariadb_taskflow_vol
2. Levanta MariaDB 11.4 montando ese volumen en /var/lib/mysql y el bind mount de /tmp/labdocker-volumenes/init.sql en /docker-entrypoint-initdb.d/init.sql: docker run -d --name db-vol-test e MARIADB_ROOT_PASSWORD=secret \ -v mariadb_taskflow_vol:/var/lib/mysql \ -v /tmp/labdocker-volumenes/init.sql:/docker-entrypoint-initdb.d/init.sql:ro mariadb:11.4
3. Verifica los datos con: docker exec db-vol-test mariadb -uroot -psecret -e 'SELECT * FROM
taskflow.tareas;'
4. Elimina el contenedor (docker rm -f db-vol-test) y levanta uno nuevo apuntando al mismo
volumen.
5. Realiza un dump SQL hacia /tmp/lab-docker-volumenes/backup/dump.sql usando docker exec.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Volumen nombrado
docker volume create mariadb_taskflow_vol
docker volume inspect mariadb_taskflow_vol --format '{{.Name}} -> {{.Mountpoint}} ({{.Driver}})'

Salida típica:
mariadb_taskflow_vol -> /var/lib/docker/volumes/mariadb_taskflow_vol/_data (local)

Clave: el volumen es un objeto de Docker con lifecycle propio. Se crea vacío
en el primer uso y sobrevive a docker rm .

Levantar MariaDB con volumen + bind mount del SQL de init
docker run -d \
--name db-vol-test \
-e MARIADB_ROOT_PASSWORD=secret \
-v mariadb_taskflow_vol:/var/lib/mysql \
-v /tmp/lab-docker-volumenes/init.sql:/docker-entrypoint-initdb.d/init.sql:ro \
mariadb:11.4

Esperar a que esté realmente lista (el init SQL corre una sola vez, con el datadir vacío):
docker logs -f db-vol-test
# ... [Note] /usr/local/bin/docker-entrypoint.sh: running /docker-entrypoint-initdb.d/init.sql
# ... [Server] Ready for connections. Version: '11.4.x' socket: '/run/mysqld/mysqld.sock'
# Ctrl+C para salir del -f

Verificación rápida de que ya responde:
until docker exec db-vol-test mariadb-admin ping -uroot -psecret --silent; do sleep 1; done
echo "MariaDB arriba"

### 3.1 — Ver los datos
docker exec db-vol-test mariadb -uroot -psecret -e 'SELECT * FROM taskflow.tareas;'

+----+----------------------------+
| id | titulo
|
+----+----------------------------+
| 1 | Aprender Volumenes Docker |
| 2 | Configurar MariaDB Persist |
+----+----------------------------+

Comprobación de que usa el volumen (no el disco del contenedor):
docker inspect db-vol-test --format '{{range .Mounts}}{{.Name}} => {{.Destination}} ({{.Type}})
{{"\n"}}{{end}}'

Destruir el contenedor y verificar que los datos NO se pierden
docker rm -f db-vol-test
docker ps -a | grep db-vol-test
docker volume ls | grep mariadb

# sin resultados → eliminado
# el volumen SIGUE ahí

Levantar un contenedor nuevo apuntando al mismo volumen:
docker run -d \
--name db-vol-test-2 \
-e MARIADB_ROOT_PASSWORD=secret \
-v mariadb_taskflow_vol:/var/lib/mysql \
mariadb:11.4
until docker exec db-vol-test-2 mariadb-admin ping -uroot -psecret --silent; do sleep 1; done
docker exec db-vol-test-2 mariadb -uroot -psecret -e 'SELECT COUNT(*) AS filas FROM
taskflow.tareas;'

+-------+
| filas |
+-------+
|
2 |
+-------+

✔ 2 filas → persistencia confirmada.

⚠️ No agregues de nuevo

-v .../init.sql:/docker-entrypoint-initdb.d/ con el

datadir ya poblado: el entrypoint ignora los init.sql si /var/lib/mysql no
está vacío. Ese es justamente el error clásico del lab.

Backup (`mariadb-dump`)
### Opción A — dump de la base completa del lab (la pedida por la consigna)
mkdir -p /tmp/lab-docker-volumenes/backup
docker exec db-vol-test-2 mariadb-dump \
-uroot -psecret \
--single-transaction \
--routines --triggers \
taskflow > /tmp/lab-docker-volumenes/backup/dump.sql
ls -lh backup/dump.sql
head -20 backup/dump.sql
grep -c "INSERT INTO" backup/dump.sql

El > archivo corre en tu host, no en el contenedor: por eso no hace falta redirigir
dentro de docker exec . Alternativa equivalente por stdout puro:
docker exec db-vol-test-2 sh -c 'mariadb-dump -uroot -psecret taskflow' > backup/dump.sql

### Opción B — todos los datos de todas las bases

docker exec db-vol-test-2 mariadb-dump -uroot -psecret --all-databases > backup/dump-all.sql

Prueba de fuego: restaurar el backup en un contenedor limpio
docker rm -f db-vol-test-2
docker volume rm mariadb_taskflow_vol
docker volume create mariadb_taskflow_vol

# ahora sí destruís el volumen

docker run -d --name db-restore \
-e MARIADB_ROOT_PASSWORD=secret \
-v mariadb_taskflow_vol:/var/lib/mysql \
mariadb:11.4
until docker exec db-restore mariadb-admin ping -uroot -psecret --silent; do sleep 1; done
# restaurar: creá la base e importá
docker exec db-restore mariadb -uroot -psecret -e 'CREATE DATABASE IF NOT EXISTS taskflow;'
docker exec -i db-restore mariadb -uroot -psecret taskflow < backup/dump.sql
docker exec db-restore mariadb -uroot -psecret -e 'SELECT * FROM taskflow.tareas;'

Los 2 registros vuelven. ✔ El backup es tu red de seguridad real.

Resumen de conceptos
ConceptoComando clave¿Sobrevive docker rm ? Volumen nombrado docker volume create Sí Bind
mount ( init.sql ) -v /ruta/host:/ruta/cont:ro Sí (lo que vive es el host) Capa writable del
contenedor /var/lib/mysql sin -v No Identidad del volumen docker volume inspect —
docker system df -v | sed -n '/VOLUMES/,/^$/p'

# uso real de volúmenes

Errores comunes
ProblemaCausaSolución init.sql no se ejecutóEl datadir ya tenía datos docker volume rm +
contenedor nuevo, o correrlo manualmente Access denied for user 'root' MariaDB aún
inicializandoEsperar Ready for connections en docker logs Los datos se pierden al borrarOlvidaste
-v vol:/var/lib/mysql Revisar con docker inspect --format '{{json .Mounts}}' Dump con 1064
syntax error Dump de MariaDB restaurado en MySQL o viceversaUsar mariadb-dump / mariadb del
mismo motor

devops-taskflow · módulo 02 · 01_lab_volumenes_y_persistencia

