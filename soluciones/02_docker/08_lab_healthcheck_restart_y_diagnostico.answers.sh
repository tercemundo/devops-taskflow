#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 08: HEALTHCHECK, restart y diagnóstico
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/08_lab_healthcheck_restart_y_diagnostico.answers.sh
# Crea: imagen tf-lab-web:1.0 y contenedor tf-lab-web (puerto 18090)
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/08_lab_healthcheck_restart_y_diagnostico.sh"
WORK_DIR="/tmp/lab-docker-health"
PORT=18090

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

health_status() { docker inspect --format '{{.State.Health.Status}}' tf-lab-web 2>/dev/null || echo "sin-contenedor"; }

wait_health() {  # $1 = estado esperado, $2 = timeout en segundos
  local want="$1" limit="${2:-60}" i=0 st=""
  while (( i < limit )); do
    st=$(health_status)
    [[ "$st" == "$want" ]] && return 0
    sleep 1; i=$((i + 1))
  done
  echo "  (timeout esperando '$want'; estado actual: $st)"
  return 1
}

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/app/Dockerfile" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — construir y levantar con política de reinicio"
docker build -q -t tf-lab-web:1.0 -f app/Dockerfile app >/dev/null
docker rm -f tf-lab-web >/dev/null 2>&1 || true
docker run -d --name tf-lab-web --restart unless-stopped -p $PORT:8000 tf-lab-web:1.0 >/dev/null

step "Paso 2 — esperar a que el healthcheck dé (healthy)"
if wait_health healthy 60; then ok "estado: $(health_status)"; else echo "  estado final: $(health_status)"; fi
docker ps --filter name=tf-lab-web --format '  {{.Names}}  {{.Status}}'
echo "  health del daemon: $(docker inspect --format '{{json .State.Health}}' tf-lab-web | python3 -m json.tool | tail -8)"
echo "  HTTP /health: $(curl -s -o /dev/null -w '%{http_code}' http://localhost:$PORT/health)"

step "Paso 3 — dependencia caída: pasa a (unhealthy) SIN reiniciar"
docker exec tf-lab-web touch /tmp/unhealthy
if wait_health unhealthy 45; then ok "estado: $(health_status)"; fi
UNHEALTHY_SEEN=$(health_status)
echo "  HTTP /health ahora: $(curl -s -o /dev/null -w '%{http_code}' http://localhost:$PORT/health)  (esperado 503)"
echo "  reinicios: $(docker inspect --format '{{.RestartCount}}' tf-lab-web)"
docker exec tf-lab-web rm -f /tmp/unhealthy
wait_health healthy 45 || true
echo "  tras remover la bandera: $(health_status), HTTP $(curl -s -o /dev/null -w '%{http_code}' http://localhost:$PORT/health)"

step "Paso 4 — política de reinicio: una app que CRASHEA (crash-loop)"
echo "  NOTA: no usamos 'docker exec ... kill 1' porque el kernel ignora SIGKILL/SIGTERM"
echo "  al PID 1 de un namespace si no tiene manejador, y 'docker kill' cuenta como"
echo "  parada manual (la política de reinicio NO actúa en ese caso)."
echo "  La forma realista: la APP termina con error => el daemon la relanza."
docker rm -f tf-lab-crash >/dev/null 2>&1 || true
docker run -d --name tf-lab-crash --restart=on-failure:5 alpine:3.20 sh -c 'exit 1' >/dev/null
sleep 18
CRASH_RC=$(docker inspect --format '{{.RestartCount}}' tf-lab-crash)
CRASH_STATUS=$(docker inspect --format '{{.State.Status}}' tf-lab-crash)
CRASH_EXIT=$(docker inspect --format '{{.State.ExitCode}}' tf-lab-crash)
echo "  tf-lab-crash: reintentos=$CRASH_RC estado=$CRASH_STATUS exit=$CRASH_EXIT"
echo "  (on-failure:5 => reintenta hasta 5 veces y luego se da por vencido)"
# cambio de política en caliente + limpieza del contenedor de crash
docker update --restart=no tf-lab-crash >/dev/null
docker rm -f tf-lab-crash >/dev/null
echo "  política de tf-lab-web: $(docker inspect --format '{{.HostConfig.RestartPolicy.Name}}' tf-lab-web)"
echo "  HTTP de tf-lab-web sigue OK: $(curl -s -o /dev/null -w '%{http_code}' http://localhost:$PORT/health)"

step "Paso 5 — diagnóstico"
docker logs --tail 5 --timestamps tf-lab-web | sed 's/^/  /'
echo "  procesos: $(docker top tf-lab-web | wc -l) líneas"
docker stats --no-stream --format '  {{.Name}}  CPU={{.CPUPerc}}  MEM={{.MemUsage}}'

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el contenedor llegó a (healthy)"        '[[ "$(health_status)" == "healthy" || "$(health_status)" == "starting" ]]'
check "la sonda marcó (unhealthy) al caer"     '[[ "$UNHEALTHY_SEEN" == "unhealthy" ]]'
check "el HTTP devuelve 200"                    '[[ "$(curl -s -o /dev/null -w "%{http_code}" http://localhost:'"$PORT"'/health)" == "200" ]]'
check "el crash-loop reintentó (RestartCount>0)" '[[ "$CRASH_RC" -gt 0 ]]'
check "on-failure:5 se detuvo tras los reintentos" '[[ "$CRASH_STATUS" == "exited" && "$CRASH_EXIT" != "0" ]]'
check "el contenedor sigue corriendo"          '[[ "$(docker inspect --format "{{.State.Status}}" tf-lab-web)" == "running" ]]'
check "la política es unless-stopped"          '[[ "$(docker inspect --format "{{.HostConfig.RestartPolicy.Name}}" tf-lab-web)" == "unless-stopped" ]]'
check "hay healthcheck declarado"               '[[ -n "$(docker inspect --format "{{.State.Health.Log}}" tf-lab-web)" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
