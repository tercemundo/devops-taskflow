#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 03: redes aisladas y healthchecks en Compose
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/03_lab_redes_aisladas_compose.answers.sh
# Crea: compose.fixed.yaml y el proyecto Compose 'tf-lab-redes'
# (contenedores tf-lab-redes-db-1 / tf-lab-redes-api-1 y sus dos redes).
# NOTA: no se levanta compose.broken.yaml a propósito: publica 3306:3306 y en
# este host ya hay un MariaDB escuchando en 3306 (fallaría por puerto ocupado).
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/03_lab_redes_aisladas_compose.sh"
WORK_DIR="/tmp/lab-docker-redes"
PROJECT=tf-lab-redes

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"
docker compose version >/dev/null 2>&1 || die "falta el plugin 'docker compose'"

if [[ ! -f "$WORK_DIR/compose.broken.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — qué está mal en compose.broken.yaml"
echo "  - db publica 3306:3306 -> expone la base a toda la red del host"
echo "    (además en ESTE host el 3306 ya está ocupado por un MariaDB local)"
echo "  - depends_on: - db sólo espera al arranque del contenedor, no a que"
echo "    MariaDB acepte conexiones => la api intenta conectar y muere"
echo "  - db y api comparten una única red: no hay segmentación"

step "Paso 2 — compose.fixed.yaml con buenas prácticas"
cat << 'EOF' > compose.fixed.yaml
services:
  db:
    image: mariadb:11.4
    environment:
      MARIADB_ROOT_PASSWORD: rootsecret
      MARIADB_DATABASE: taskflow
    networks:                # la DB vive SOLO en la red interna
      - backend-net
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 5s
      timeout: 3s
      retries: 20
      start_period: 20s

  api:
    image: python:3.12-slim
    command: ["sh", "-c", "python -c 'import socket; s=socket.create_connection((\"db\", 3306), 2); print(\"DB CONECTADA OK\")' && sleep 3600"]
    depends_on:
      db:
        condition: service_healthy   # espera a que MariaDB esté SANA
    networks:                # la api es la única que toca ambas redes
      - frontend-net
      - backend-net

networks:
  frontend-net:
  backend-net:
    internal: true           # sin salida a Internet ni al host
EOF

step "Paso 3 — levantar el proyecto (espera al healthcheck de db)"
docker compose -f compose.fixed.yaml -p "$PROJECT" up -d --wait
docker compose -f compose.fixed.yaml -p "$PROJECT" ps

step "Paso 4 — la api conectó DESPUÉS de que db estuviera sana"
docker logs "${PROJECT}-api-1" 2>&1 | sed 's/^/  /'

step "Paso 5 — aislamiento: la db no publica puertos y backend es internal"
echo "  puertos publicados de db: '$(docker port "${PROJECT}-db-1")' (vacío = correcto)"
docker network inspect "${PROJECT}_backend-net" --format '  backend-net internal={{.Internal}}'
docker network inspect "${PROJECT}_frontend-net" --format '  frontend-net internal={{.Internal}}'
echo "  redes del contenedor db:"
docker inspect "${PROJECT}-db-1" --format '{{range $k,$v := .NetworkSettings.Networks}}    {{$k}}{{println}}{{end}}'

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "la api logueó DB CONECTADA OK"       'docker logs tf-lab-redes-api-1 2>&1 | grep "DB CONECTADA OK" >/dev/null'
check "db quedó healthy"                    '[[ "$(docker inspect --format "{{.State.Health.Status}}" tf-lab-redes-db-1)" == "healthy" ]]'
check "db NO publica el 3306 al host"       '[[ -z "$(docker port tf-lab-redes-db-1)" ]]'
check "backend-net es internal"             '[[ "$(docker network inspect tf-lab-redes_backend-net --format "{{.Internal}}")" == "true" ]]'
check "db sólo está en backend-net"         '[[ "$(docker inspect tf-lab-redes-db-1 --format "{{len .NetworkSettings.Networks}}")" == "1" ]]'
check "api está en las dos redes"           '[[ "$(docker inspect tf-lab-redes-api-1 --format "{{len .NetworkSettings.Networks}}")" == "2" ]]'
check "depends_on usa service_healthy"      'grep -q "condition: service_healthy" compose.fixed.yaml'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
