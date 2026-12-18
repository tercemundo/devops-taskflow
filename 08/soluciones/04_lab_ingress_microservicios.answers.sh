#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 04 (08_app_integrador): Ingress + microservicios
#
# Verifica, sobre el clúster real y por el Ingress de Traefik (no port-forward):
#   . el Ingress del frontend y el del audit-worker existen y tienen host/clase
#   . GET / por el host devuelve la SPA (200, HTML)
#   . POST/GET /api/ por el host funcionan y persisten (frontend -> backend)
#   . GET /audit/health/live enruta al SEGUNDO microservicio (stripPrefix OK)
#   . un host desconocido NO matchea (404 del router), no cae en taskflow
#   . el evento creado por /api/ llega al audit-worker
#
# Requiere el lab 03 desplegado (core.yaml aplicado). Re-ejecutable.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/04_lab_ingress_microservicios.sh"
WORK_DIR="/tmp/lab-app-ingress"
EXPECTED_WORK_DIR="/tmp/lab-app-ingress"
OWNER="04_lab_ingress_microservicios"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="${NS:-taskflow-app}"
HOST="${HOST:-taskflow.local}"

export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
command -v curl >/dev/null 2>&1 || die "falta curl"
command -v docker >/dev/null 2>&1 || die "falta docker"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

step "Paso 0 — escenario y stack base"
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] || { echo "  regenerando escenario"; bash "$SETUP" >/dev/null; }
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de este lab"
for d in backend-api audit-worker frontend; do
  kubectl -n "$NS" get deploy "$d" >/dev/null 2>&1 \
    || die "falta deployment/$d: ¿corriste el lab 03?"
done
ok "escenario y stack base presentes (lab 03)"

step "Paso 1 — descubrir el puerto del host de Traefik"
PORT="$(docker ps --filter name=k3d-tf-lab-serverlb --format '{{.Ports}}' \
  | grep -oE '0\.0\.0\.0:[0-9]+->80/tcp' | sed -E 's/.*:([0-9]+)->80.*/\1/' | head -1)"
PORT="${PORT:-18082}"
ok "Traefik publicado en 127.0.0.1:$PORT"

step "Paso 2 — aplicar los Ingress"
bash "$WORK_DIR/expose.sh" >/dev/null 2>&1
kubectl -n "$NS" get ingress taskflow >/dev/null 2>&1 && ok "Ingress taskflow existe" || check "Ingress taskflow" false
kubectl -n "$NS" get ingress taskflow-audit >/dev/null 2>&1 && ok "Ingress taskflow-audit existe" || check "Ingress taskflow-audit" false
cls="$(kubectl -n "$NS" get ingress taskflow -o jsonpath='{.spec.ingressClassName}')"
[[ "$cls" == "traefik" ]] && ok "ingressClassName=traefik" || check "ingressClassName" test "$cls" = traefik
h="$(kubectl -n "$NS" get ingress taskflow -o jsonpath='{.spec.rules[0].host}')"
[[ "$h" == "$HOST" ]] && ok "host del Ingress = $HOST" || check "host del Ingress" test "$h" = "$HOST"
mw="$(kubectl -n "$NS" get middleware strip-audit -o jsonpath='{.spec.stripPrefix.prefixes[0]}' 2>/dev/null || true)"
[[ "$mw" == "/audit" ]] && ok "Middleware strip-audit configurado" || check "Middleware strip-audit" test "$mw" = /audit

# Esperar a que Traefik registre las rutas.
step "Paso 3 — esperar propagación de rutas en Traefik"
ready=0
for _ in $(seq 1 40); do
  code="$(curl -s -o /dev/null -w '%{http_code}' -H "Host: $HOST" "http://127.0.0.1:$PORT/" || true)"
  [[ "$code" == "200" ]] && { ready=1; break; }
  sleep 0.5
done
check "ruta / responde 200 por el Ingress" test "$ready" = "1"

step "Paso 4 — el frontend sirve la SPA"
ctype="$(curl -s -D - -o /dev/null -H "Host: $HOST" "http://127.0.0.1:$PORT/" | awk -F': ' 'tolower($1)=="content-type"{print $2}' | tr -d '\r')"
grep -qi 'text/html' <<<"$ctype" && ok "GET / devuelve text/html ($ctype)" || check "GET / es HTML" false
body="$(curl -s -H "Host: $HOST" "http://127.0.0.1:$PORT/")"
grep -q 'id="root"' <<<"$body" && ok "el HTML contiene el contenedor de la SPA (#root)" || check "HTML de la SPA" false

step "Paso 5 — API por el Ingress: crear y listar (frontend -> backend)"
title="ing-$(date +%s)"
created="$(curl -s -X POST -H "Host: $HOST" -H 'Content-Type: application/json' \
  -d "{\"title\":\"$title\"}" "http://127.0.0.1:$PORT/api/tasks")"
grep -q "\"title\":\"$title\"" <<<"$created" \
  && ok "POST /api/tasks creó la tarea" || { check "POST /api/tasks" false; echo "       $created"; }
listed="$(curl -s -H "Host: $HOST" "http://127.0.0.1:$PORT/api/tasks")"
grep -q "\"title\":\"$title\"" <<<"$listed" \
  && ok "GET /api/tasks devuelve la tarea" || check "GET /api/tasks" false

step "Paso 6 — /audit/ enruta al SEGUNDO microservicio (stripPrefix)"
# Traefik no aplica el Ingress ni el Middleware en el instante en que se
# crean: tarda uno o dos segundos en recargar su configuración. Si se consulta
# enseguida, el router todavía no existe y la respuesta es un 404 que parece
# un error de enrutado cuando sólo es una carrera de arranque. Se reintenta.
audit_body=""
for _ in $(seq 1 20); do
  audit_body="$(curl -s -H "Host: $HOST" "http://127.0.0.1:$PORT/audit/health/live")"
  grep -q '"ok"' <<<"$audit_body" && break
  sleep 0.5
done
if grep -q '"ok"' <<<"$audit_body"; then
  ok "/audit/health/live responde del audit-worker (stripPrefix funcionó)"
else
  check "/audit/health/live enruta al audit-worker" false
  echo "       respuesta: $audit_body"
  echo "       (si es un 404, revisá: kubectl -n $NS get ingress,middleware)"
fi

step "Paso 7 — un host desconocido NO matchea"
other="$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: otro.local' "http://127.0.0.1:$PORT/")"
# Traefik responde 404 cuando ningún router matchea el host.
[[ "$other" == "404" ]] \
  && ok "host desconocido -> 404 (no cae en taskflow)" \
  || warn "host desconocido devolvió $other (esperado 404; puede variar por la versión de Traefik)"

step "Paso 8 — el evento llegó al audit-worker"
audit_ok=0
for _ in $(seq 1 20); do
  if kubectl -n "$NS" logs -l app=audit-worker --tail=40 2>/dev/null | grep "AUDIT.*$title" >/dev/null; then
    audit_ok=1; break
  fi
  sleep 0.5
done
[[ "$audit_ok" == "1" ]] && ok "audit-worker registró el evento de la tarea" || check "evento en audit-worker" false

echo
if (( fail )); then
  printf '\033[31mRESULTADO: hubo fallas\033[0m\n'; exit 1
fi
printf '\033[32mRESULTADO: todas las verificaciones OK\033[0m\n'
printf '\033[32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m\n'
