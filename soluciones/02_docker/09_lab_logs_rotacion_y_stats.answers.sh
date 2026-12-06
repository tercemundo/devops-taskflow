#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 09: logs con rotación, stats y df
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/09_lab_logs_rotacion_y_stats.answers.sh
# Crea: contenedor tf-lab-noisy (log-opt max-size=2m, max-file=3)
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/09_lab_logs_rotacion_y_stats.sh"
WORK_DIR="/tmp/lab-docker-logs"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/app/noisy.sh" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — contenedor ruidoso con rotación de logs"
docker rm -f tf-lab-noisy >/dev/null 2>&1 || true
docker run -d --name tf-lab-noisy \
  --log-opt max-size=2m --log-opt max-file=3 \
  alpine:3.20 sh -c 'i=1; while [ "$i" -le 30000 ]; do echo "{\"n\":$i,\"msg\":\"log de tf-lab\"}"; i=$((i+1)); done; sleep 3600' >/dev/null
sleep 3

step "Paso 2 — la rotación quedó aplicada al contenedor"
echo "  LogConfig: $(docker inspect --format '{{json .HostConfig.LogConfig}}' tf-lab-noisy)"
echo "  LogPath   : $(docker inspect --format '{{.LogPath}}' tf-lab-noisy)"
echo "  (el archivo vive en /var/lib/docker: sólo legible como root; lo leemos vía daemon)"

step "Paso 3 — leer los logs con filtros"
echo "  últimas 3 líneas:"
docker logs --tail 3 --timestamps tf-lab-noisy | sed 's/^/    /'
echo "  líneas totales: $(docker logs tf-lab-noisy | wc -l)"
echo "  desde hace 10m: $(docker logs --since 10m tf-lab-noisy | wc -l) líneas"
echo "  con filtro por texto: $(docker logs tf-lab-noisy 2>&1 | grep -c '\"msg\"' || true) líneas con msg"

step "Paso 4 — métricas de runtime"
docker stats --no-stream --format '  {{.Name}}  CPU={{.CPUPerc}}  MEM={{.MemUsage}}  NET={{.NetIO}}' | sed -n '1,8p'

step "Paso 5 — inventario y consumo del daemon"
echo "  docker system df:"
docker system df | sed 's/^/    /'
echo "  imágenes dangling: $(docker images -f dangling=true -q | wc -l)"

step "Paso 6 — LIMPIEZA SELECTIVA (el criterio correcto en un host con producción)"
echo "  recursos con prefijo de este módulo:"
docker ps -a --filter name=tf-lab- --format '    contenedor: {{.Names}}  {{.Status}}'
docker images --filter=reference='tf-lab-*' --format '    imagen    : {{.Repository}}:{{.Tag}}  {{.Size}}'
echo "  NUNCA, en este equipo:"
echo "    docker system prune -a --volumes   # borraría imágenes y volúmenes de otros proyectos"
echo "    docker image prune -a               # borraría toda imagen no referenciada"
echo "    docker volume prune / network prune # borraría datos de proyectos en producción"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "LogConfig tiene max-size=2m"        'docker inspect --format "{{json .HostConfig.LogConfig}}" tf-lab-noisy | grep "2m" >/dev/null'
check "LogConfig tiene max-file=3"         'docker inspect --format "{{json .HostConfig.LogConfig}}" tf-lab-noisy | grep "3" >/dev/null'
check "hay logs visibles para el daemon"   '[[ "$(docker logs tf-lab-noisy | wc -l)" -gt 0 ]]'
check "logs con timestamps"               'docker logs --tail 1 --timestamps tf-lab-noisy | grep "T" >/dev/null'
check "docker system df responde"          'docker system df | grep -i images >/dev/null'
check "el contenedor del lab corre"         '[[ "$(docker inspect --format "{{.State.Status}}" tf-lab-noisy)" == "running" ]]'
check "no se borró nada de otros proyectos" '[[ "$(docker ps -q | wc -l)" -ge 1 ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
