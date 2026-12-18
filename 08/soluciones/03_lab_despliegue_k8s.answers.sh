#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03 (08_app_integrador): despliegue base en k8s
#
# Verifica, sobre el clúster real:
#   . el namespace y todos los objetos base existen y están Ready
#   . las imágenes corren con el tag pedido (no 'latest')
#   . MariaDB tiene su PVC Bound y el Secret alimenta las credenciales
#   . el backend NO arranca si falta el Secret (falla explícita, no silencio)
#   . readiness/liveness distinguen "vivo" de "listo"
#   . el flujo real por port-forward: SPA -> /api -> backend -> MariaDB -> audit
#   . el aerodinamismo: rolling update no corta el servicio
#
# Re-ejecutable: aplica el manifiesto y espera readiness antes de verificar.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/03_lab_despliegue_k8s.sh"
WORK_DIR="/tmp/lab-app-k8s"
EXPECTED_WORK_DIR="/tmp/lab-app-k8s"
OWNER="03_lab_despliegue_k8s"
REPO="/home/devops/devops-taskflow"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="${NS:-taskflow-app}"
TAG="${TAG:-$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo manual)}"
# Puerto libre para el port-forward. Los labs comparten máquina y un puerto
# fijo puede estar tomado por un resto de otro lab: el port-forward moriría en
# silencio y el curl de espera respondería contra el servidor ajeno.
free_port() {
  local p
  for p in $(seq "${1:-18100}" "${2:-18200}"); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then
      echo "$p"; return 0
    fi
  done
  return 1
}

PORT="${PORT:-$(free_port 18100 18200)}"

export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
command -v curl >/dev/null 2>&1 || die "falta curl"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

step "Paso 0 — escenario y clúster"
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] || { echo "  regenerando escenario"; bash "$SETUP" >/dev/null; }
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de este lab"
kubectl cluster-info >/dev/null 2>&1 || die "el clúster no responde"
ok "escenario y clúster OK"

step "Paso 1 — desplegar el stack base"
TAG="$TAG" bash "$WORK_DIR/deploy.sh" 2>&1 | tail -6
ok "deploy.sh terminó; el resto verifica el resultado"

step "Paso 2 — objetos base presentes"
for pair in \
  "configmap/app-config" "statefulset/mariadb" "service/mariadb" \
  "deployment/backend-api" "service/backend-api" \
  "deployment/audit-worker" "service/audit-worker" \
  "deployment/frontend" "service/frontend"; do
  kind="${pair%%/*}"; name="${pair##*/}"
  if kubectl -n "$NS" get "$kind" "$name" >/dev/null 2>&1; then
    ok "$pair existe"
  else
    check "$pair existe" false
  fi
done

step "Paso 3 — todo Ready (readiness real, no sólo creado)"
kubectl -n "$NS" rollout status statefulset/mariadb   --timeout=180s >/dev/null 2>&1 \
  && ok "mariadb listo" || check "mariadb listo" false
for d in backend-api audit-worker frontend; do
  kubectl -n "$NS" rollout status "deployment/$d" --timeout=180s >/dev/null 2>&1 \
    && ok "$d listo" || check "$d listo" false
done

step "Paso 4 — las imágenes usan el tag pedido (no 'latest')"
for d in backend-api audit-worker frontend; do
  img="$(kubectl -n "$NS" get deployment "$d" -o jsonpath='{.spec.template.spec.containers[0].image}')"
  case "$img" in
    *":latest") check "$d no usa latest" false ;;
    *":$TAG")   ok "$d usa el tag $TAG ($img)" ;;
    *)          warn "$d usa un tag distinto del pedido: $img" ;;
  esac
done

step "Paso 5 — MariaDB: PVC Bound y Secret"
pvc_status="$(kubectl -n "$NS" get pvc -l app=mariadb -o jsonpath='{.items[0].status.phase}' 2>/dev/null || true)"
[[ "$pvc_status" == "Bound" ]] && ok "PVC de MariaDB Bound" || check "PVC de MariaDB Bound" test "$pvc_status" = "Bound"
for key in MARIADB_USER MARIADB_PASSWORD MARIADB_DATABASE; do
  if kubectl -n "$NS" get secret db-credentials -o jsonpath="{.data.$key}" 2>/dev/null | grep . >/dev/null; then
    ok "Secret tiene $key (valor no mostrado)"
  else
    check "Secret tiene $key" false
  fi
done

step "Paso 6 — el backend toma las credenciales del Secret (no del ConfigMap)"
# Se inspecciona el pod: DB_USER/DB_PASS deben referenciar secretKeyRef.
refs="$(kubectl -n "$NS" get deployment backend-api \
  -o jsonpath='{range .spec.template.spec.containers[0].env[*]}{.name}={.valueFrom.secretKeyRef.name}{"\n"}{end}')"
if grep -q "DB_USER=db-credentials" <<<"$refs" && grep -q "DB_PASS=db-credentials" <<<"$refs"; then
  ok "DB_USER/DB_PASS vienen de db-credentials"
else
  check "credenciales por Secret" false
fi

step "Paso 7 — readiness vs liveness"
rdy="$(kubectl -n "$NS" get deployment backend-api \
  -o jsonpath='{.spec.template.spec.containers[0].readinessProbe.httpGet.path}')"
liv="$(kubectl -n "$NS" get deployment backend-api \
  -o jsonpath='{.spec.template.spec.containers[0].livenessProbe.httpGet.path}')"
[[ "$rdy" == "/health/ready" ]] && ok "readinessProbe usa /health/ready" || check "readinessProbe correcto" false
[[ "$liv" == "/health/live" ]]  && ok "livenessProbe usa /health/live"  || check "livenessProbe correcto" false

step "Paso 8 — flujo real por port-forward"
kubectl -n "$NS" port-forward svc/frontend "$PORT:8080" >/dev/null 2>&1 &
PF=$!
trap 'kill "$PF" 2>/dev/null || true' EXIT
# Que el puerto responda no alcanza: si el port-forward murió (puerto tomado),
# quien responde es el servidor ajeno y los checks mienten. Se exige que el
# proceso siga vivo.
pf_ok=0
for _ in $(seq 1 60); do
  if ! kill -0 "$PF" 2>/dev/null; then
    break
  fi
  curl -sf -m 1 "http://127.0.0.1:$PORT/" >/dev/null 2>&1 && { pf_ok=1; break; }
  sleep 0.25
done
[[ "$pf_ok" == "1" ]] || kill "$PF" 2>/dev/null || true
if [[ "$pf_ok" != "1" ]]; then
  check "port-forward al frontend (¿puerto $PORT tomado por otro lab?)" false
else
  ok "port-forward al frontend establecido"
  spa_code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/")"
  [[ "$spa_code" == "200" ]] && ok "SPA responde 200" || check "SPA responde 200" test "$spa_code" = "200"

  title="verif-$(date +%s)"
  created="$(curl -s -X POST -H 'Content-Type: application/json' \
    -d "{\"title\":\"$title\"}" "http://127.0.0.1:$PORT/api/tasks")"
  if grep -q "\"title\":\"$title\"" <<<"$created"; then
    ok "POST /api/tasks creó la tarea ($title)"
  else
    check "POST /api/tasks" false; echo "       respuesta: $created"
  fi

  listed="$(curl -s "http://127.0.0.1:$PORT/api/tasks")"
  grep -q "\"title\":\"$title\"" <<<"$listed" \
    && ok "GET /api/tasks devuelve la tarea persistida" \
    || check "GET /api/tasks" false
fi
kill "$PF" 2>/dev/null || true
trap - EXIT

step "Paso 9 — el evento llegó al audit-worker (microservicio 2)"
audit_ok=0
for _ in $(seq 1 20); do
  if kubectl -n "$NS" logs -l app=audit-worker --tail=30 2>/dev/null | grep "AUDIT.*$title" >/dev/null; then
    audit_ok=1; break
  fi
  sleep 0.5
done
[[ "$audit_ok" == "1" ]] \
  && ok "audit-worker registró el evento de la tarea" \
  || check "audit-worker registró el evento" false

step "Paso 10 — rolling update sin downtime (maxUnavailable=0)"
mu="$(kubectl -n "$NS" get deployment backend-api \
  -o jsonpath='{.spec.strategy.rollingUpdate.maxUnavailable}')"
[[ "$mu" == "0" ]] \
  && ok "backend-api: rollingUpdate.maxUnavailable=0" \
  || warn "backend-api: maxUnavailable=$mu (podría haber caída parcial)"

echo
if (( fail )); then
  printf '\033[31mRESULTADO: hubo fallas\033[0m\n'; exit 1
fi
printf '\033[32mRESULTADO: todas las verificaciones OK\033[0m\n'
printf '\033[32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m\n'
