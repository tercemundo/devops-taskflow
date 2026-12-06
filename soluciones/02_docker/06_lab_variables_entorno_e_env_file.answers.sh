#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 06: variables de entorno con -e y --env-file
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/06_lab_variables_entorno_e_env_file.answers.sh
# Crea la imagen tf-lab-env:1.0 y contenedores temporales tf-lab-*; borra los
# contenedores al terminar. El directorio del lab lo limpia su .cleanup.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/06_lab_variables_entorno_e_env_file.sh"
WORK_DIR="/tmp/lab-docker-env"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

cleanup_tmp() {
  docker rm -f tf-lab-env-check >/dev/null 2>&1 || true
  docker rm -f tf-lab-compose >/dev/null 2>&1 || true
}
trap cleanup_tmp EXIT

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/app/Dockerfile" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 0 — construir la imagen que muestra su entorno"
docker build -q -t tf-lab-env:1.0 -f app/Dockerfile app

step "Paso 1 — pasar valores con -e"
docker run --rm -e APP_ENV=production -e LOG_LEVEL=debug tf-lab-env:1.0
echo "  printenv puntual: $(docker run --rm -e APP_ENV=production alpine:3.20 printenv APP_ENV)"
echo "  -e SIN valor hereda del host: $(MY_VAR=desde_el_host docker run --rm -e MY_VAR alpine:3.20 printenv MY_VAR)"

step "Paso 2 — pasar muchas variables con --env-file"
docker run --rm --env-file "$WORK_DIR/app.env" alpine:3.20 printenv | grep -E '^(APP_|DB_|LOG_)' | sed 's/^/  /'
docker run --rm --env-file "$WORK_DIR/app.env" tf-lab-env:1.0

step "Paso 3 — qué guardó realmente el daemon (docker inspect)"
CID=$(docker run -d --name tf-lab-env-check --env-file "$WORK_DIR/app.env" alpine:3.20 sleep 300)
echo "  .Config.Env del contenedor:"
docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$CID" | sed 's/^/    /'
echo "  desde dentro: $(docker exec "$CID" printenv DB_HOST)"

step "Paso 4 — jerarquía de prelación"
echo "  --env-file LOG_LEVEL=$(docker run --rm --env-file "$WORK_DIR/app.env" alpine:3.20 printenv LOG_LEVEL)"
echo "  con -e encima: $(docker run --rm --env-file "$WORK_DIR/app.env" -e LOG_LEVEL=trace alpine:3.20 printenv LOG_LEVEL)   <- gana el -e"
docker rm -f "$CID" >/dev/null

step "Paso 5 — en Compose: env_file vs environment"
if docker compose version >/dev/null 2>&1; then
  docker compose -f "$WORK_DIR/compose.env.example.yaml" run --rm api 2>&1 | grep -E '^(APP_|LOG_|DB_|TASKFLOW_)' | sed 's/^/  /' || true
  docker compose -f "$WORK_DIR/compose.env.example.yaml" down -v >/dev/null 2>&1 || true
else
  echo "  (plugin 'docker compose' no disponible; se omite el paso 5)"
fi

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "-e llega al proceso"        '[[ "$(docker run --rm -e APP_ENV=production alpine:3.20 printenv APP_ENV)" == "production" ]]'
check "-e sin valor toma el host"  '[ -n "$(MY_VAR=desde_el_host docker run --rm -e MY_VAR alpine:3.20 printenv MY_VAR)" ]'
check "--env-file carga DB_HOST"   '[ "$(docker run --rm --env-file app.env alpine:3.20 printenv DB_HOST)" == "mariadb" ]'
check "las env quedan en .Config.Env" 'docker run -d --name tf-lab-inspect --env-file app.env alpine:3.20 sleep 30 >/dev/null && sleep 1 && docker inspect --format "{{range .Config.Env}}{{println .}}{{end}}" tf-lab-inspect | grep "^DB_PORT=3306$" >/dev/null && docker rm -f tf-lab-inspect >/dev/null'
check "-e pisa a --env-file"       '[[ "$(docker run --rm --env-file app.env -e LOG_LEVEL=trace alpine:3.20 printenv LOG_LEVEL)" == "trace" ]]'
check "la imagen del lab existe"   'docker image inspect tf-lab-env:1.0 >/dev/null 2>&1'
check "no quedan contenedores tmp" '! docker ps -a --format "{{.Names}}" | grep "^tf-lab-env-check$" >/dev/null'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
