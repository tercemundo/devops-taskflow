#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 01: volúmenes, bind mounts y backup
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/01_lab_volumenes_y_persistencia.answers.sh
# Crea: volumen mariadb_taskflow_vol, contenedor db-vol-test (sin puerto
# publicado: no pisa al MariaDB local del host) y backup/dump.sql.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/01_lab_volumenes_y_persistencia.sh"
WORK_DIR="/tmp/lab-docker-volumenes"
VOL=mariadb_taskflow_vol
DB=db-vol-test

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/init.sql" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"
mkdir -p backup

step "Paso 1 — volumen nombrado + MariaDB con bind mount del init.sql"
docker rm -f "$DB" >/dev/null 2>&1 || true
docker volume create "$VOL" >/dev/null
docker volume inspect "$VOL" --format '  {{.Name}} -> {{.Mountpoint}} ({{.Driver}})'
docker run -d --name "$DB" -e MARIADB_ROOT_PASSWORD=secret \
  -v "$VOL":/var/lib/mysql \
  -v "$WORK_DIR/init.sql":/docker-entrypoint-initdb.d/init.sql:ro \
  mariadb:11.4 >/dev/null

step "Paso 2 — esperar a que MariaDB inicialice"
READY=0
for i in $(seq 1 60); do
  if docker exec "$DB" mariadb -uroot -psecret -e 'SELECT 1' >/dev/null 2>&1; then
    READY=1; break
  fi
  sleep 2
done
[[ "$READY" == "1" ]] || { docker logs --tail 20 "$DB"; die "MariaDB no quedó lista"; }
echo "  lista tras $((i * 2))s aprox."
docker exec "$DB" mariadb -uroot -psecret -e 'SELECT * FROM taskflow.tareas;' | sed 's/^/  /'

step "Paso 3 — destruir el contenedor: el volumen sobrevive"
docker rm -f "$DB" >/dev/null
docker volume inspect "$VOL" --format '  el volumen sigue: {{.Name}}'
docker run -d --name "$DB" -e MARIADB_ROOT_PASSWORD=secret \
  -v "$VOL":/var/lib/mysql mariadb:11.4 >/dev/null
for i in $(seq 1 60); do
  if docker exec "$DB" mariadb -uroot -psecret -e 'SELECT 1' >/dev/null 2>&1; then break; fi
  sleep 2
done
ROWS=$(docker exec "$DB" mariadb -uroot -psecret -N -e 'SELECT COUNT(*) FROM taskflow.tareas;')
echo "  filas en taskflow.tareas tras recrear el contenedor: $ROWS"

step "Paso 4 — backup con mariadb-dump hacia el host"
docker exec "$DB" mariadb-dump -uroot -psecret taskflow > backup/dump.sql
ls -lh backup/dump.sql | sed 's/^/  /'
grep -m1 'CREATE TABLE' backup/dump.sql | sed 's/^/  /'

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el volumen nombrado existe"            'docker volume inspect mariadb_taskflow_vol >/dev/null 2>&1'
check "los datos sobrevivieron al docker rm"  '[[ "$ROWS" == "2" ]]'
check "el dump SQL no está vacío"             '[[ -s backup/dump.sql ]]'
check "el dump contiene la tabla tareas"      'grep -q "CREATE TABLE" backup/dump.sql'
check "el contenedor quedó corriendo"         '[[ "$(docker inspect --format "{{.State.Status}}" db-vol-test)" == "running" ]]'
check "la DB no expone puertos al host"       '[[ -z "$(docker port db-vol-test)" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
