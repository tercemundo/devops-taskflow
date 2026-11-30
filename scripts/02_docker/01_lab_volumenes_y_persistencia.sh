#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-volumenes"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/backup"
cd "$WORK_DIR"

cat << 'EOF' > init.sql
CREATE DATABASE IF NOT EXISTS taskflow;
USE taskflow;
CREATE TABLE IF NOT EXISTS tareas (
    id INT AUTO_INCREMENT PRIMARY KEY,
    titulo VARCHAR(100) NOT NULL
);
INSERT INTO tareas (titulo) VALUES ('Aprender Volumenes Docker'), ('Configurar MariaDB Persistente');
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Volumenes Nombrados, Bind Mounts y Backup):"
echo "1. Crea un volumen nombrado: docker volume create mariadb_taskflow_vol"
echo "2. Levanta MariaDB 11.4 montando ese volumen en /var/lib/mysql y el bind mount"
echo "   de $WORK_DIR/init.sql en /docker-entrypoint-initdb.d/init.sql:"
echo "   docker run -d --name db-vol-test -e MARIADB_ROOT_PASSWORD=secret \"
echo "     -v mariadb_taskflow_vol:/var/lib/mysql \"
echo "     -v $WORK_DIR/init.sql:/docker-entrypoint-initdb.d/init.sql:ro mariadb:11.4"
echo "3. Verifica los datos con: docker exec db-vol-test mariadb -uroot -psecret -e 'SELECT * FROM taskflow.tareas;'"
echo "4. Elimina el contenedor (docker rm -f db-vol-test) y levanta uno nuevo apuntando al mismo volumen."
echo "5. Realiza un dump SQL hacia $WORK_DIR/backup/dump.sql usando docker exec."
echo "================================================================="
