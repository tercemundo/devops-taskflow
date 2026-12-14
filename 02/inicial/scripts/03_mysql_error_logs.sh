#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Lab 03: MySQL sin parámetros (error), ver logs, y re-correr bien
# Módulo: 02 (Docker & Compose) · Inicial · Fundamentos
#
# Deja armado:
#   - Imagen mysql:8.0 descargada
#   - Nada corriendo: el alumno debe provocar el error y ver los logs
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-docker-03-mysql"
mkdir -p "$WORK_DIR"

# Pre-bajamos mysql para que no espere la descarga
docker pull mysql:8.0 >/dev/null 2>&1

cat << 'EOF'
=================================================================
ESCENARIO LISTO EN: $WORK_DIR

La imagen mysql:8.0 YA ESTÁ DESCARGADA.

CONSIGNA:
1. Intentá correr MySQL SIN variables de entorno obligatorias:
      docker run -d --name mysql-mal mysql:8.0

   Esto va a fallar porque MySQL requiere al menos MYSQL_ROOT_PASSWORD.

2. Verificá que el contenedor está en estado "Exited" o "Restarting":
      docker ps -a --filter name=mysql-mal

3. **Ved los logs de error** (la clave del ejercicio):
      docker logs mysql-mal

   Verás el error: "MYSQL_ROOT_PASSWORD not set" o similar.

4. Borrá el contenedor fallido:
      docker rm -f mysql-mal

5. Ahora corré MySQL BIEN, con las variables requeridas:
      docker run -d \
        --name mysql-bien \
        -e MYSQL_ROOT_PASSWORD=rootpass \
        -e MYSQL_DATABASE=testdb \
        -e MYSQL_USER=devops \
        -e MYSQL_PASSWORD=devpass \
        mysql:8.0

6. Esperá unos segundos y verificá que está sano:
      docker ps --filter name=mysql-bien
      docker logs mysql-bien | tail -5

7. Probá conectar desde otro contenedor (cliente MySQL):
      docker run --rm --link mysql-bien:mysql mysql:8.0 \
        mysql -hmysql -udevops -pdevpass -e "SELECT 1;"

8. Limpieza:
      docker rm -f mysql-bien

=================================================================
EOF
