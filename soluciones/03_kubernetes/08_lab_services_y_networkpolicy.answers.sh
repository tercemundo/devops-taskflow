#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 08: Service y NetworkPolicy ingress
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/08_lab_services_y_networkpolicy.answers.sh
# Requisitos: kubectl, clúster accesible y CNI con enforcement de NetworkPolicy.
# Crea: namespace taskflow-net y sus recursos; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/08_lab_services_y_networkpolicy.sh"
WORK_DIR="/tmp/lab-k8s-network"
NS="taskflow-net"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/web.yaml" \
  || ! -f "$WORK_DIR/clients.yaml" \
  || ! -f "$WORK_DIR/networkpolicy-default-deny.yaml" \
  || ! -f "$WORK_DIR/networkpolicy-allow-allowed.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

ready_endpoints() {
  local ips
  ips="$(kubectl -n "$NS" get endpoints web-svc \
    -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
  if [[ -z "${ips//[[:space:]]/}" ]]; then
    printf '0\n'
  else
    wc -w <<<"$ips"
  fi
}

wait_for_endpoints() { # $1 = cantidad esperada, $2 = timeout en segundos
  local expected="$1" timeout="$2" current=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(ready_endpoints)"
    (( current == expected )) && return 0
    sleep 2
  done
  printf '  Timeout: endpoints ready=%s, esperados=%s\n' "$current" "$expected" >&2
  return 1
}

http_request() { # $1 = Pod cliente
  kubectl -n "$NS" exec "$1" -- \
    wget -q -O /dev/null -T 3 http://web-svc/ >/dev/null 2>&1
}

wait_http() { # $1 = Pod, $2 = exito|fallo, $3 = timeout
  local pod="$1" expected="$2" timeout="$3" result streak=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if http_request "$pod"; then
      result="exito"
    else
      result="fallo"
    fi
    if [[ "$result" == "$expected" ]]; then
      streak=$((streak + 1))
    else
      streak=0
    fi
    printf '  %s: resultado=%s, racha esperada=%s/2\n' "$pod" "$result" "$streak"
    # Dos resultados consecutivos evitan aprobar por un intento transitorio.
    (( streak >= 2 )) && return 0
    sleep 2
  done
  printf '  Timeout esperando %s en %s\n' "$expected" "$pod" >&2
  return 1
}

step "Paso 1 — namespace, web y clientes sin NetworkPolicies"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
# Baseline repetible: quita sólo políticas y clientes bare de este lab.
kubectl -n "$NS" delete networkpolicy web-default-deny web-allow-allowed \
  --ignore-not-found=true --wait=true --timeout=60s
kubectl -n "$NS" delete pod client-allowed client-denied \
  --ignore-not-found=true --wait=true --timeout=60s
kubectl apply -f web.yaml -f clients.yaml
kubectl -n "$NS" rollout status deployment/web --timeout=240s
for client in client-allowed client-denied; do
  kubectl -n "$NS" wait --for=condition=Ready "pod/$client" --timeout=180s
done
wait_for_endpoints 3 90 || die "web-svc no reunió los 3 endpoints Ready"
kubectl -n "$NS" get pods,svc,endpoints -o wide

step "Paso 2 — ambos clientes tienen HTTP antes de las políticas"
BEFORE_ALLOWED_OK=0
BEFORE_DENIED_OK=0
if wait_http client-allowed exito 60; then
  BEFORE_ALLOWED_OK=1
else
  die "client-allowed no pudo consultar web-svc antes de aplicar políticas"
fi
if wait_http client-denied exito 60; then
  BEFORE_DENIED_OK=1
else
  die "client-denied no pudo consultar web-svc antes de aplicar políticas"
fi

step "Paso 3 — default-deny ingress para app=web"
kubectl apply -f networkpolicy-default-deny.yaml
DENY_ALLOWED_BLOCKED_OK=0
DENY_DENIED_BLOCKED_OK=0
if wait_http client-allowed fallo 60; then
  DENY_ALLOWED_BLOCKED_OK=1
else
  echo "  La política no bloqueó al cliente allowed; revisá el enforcement del CNI."
fi
if wait_http client-denied fallo 60; then
  DENY_DENIED_BLOCKED_OK=1
else
  echo "  La política no bloqueó al cliente denied; revisá el enforcement del CNI."
fi

step "Paso 4 — permitir TCP/80 sólo desde access=allowed"
kubectl apply -f networkpolicy-allow-allowed.yaml
ALLOWED_HTTP_OK=0
DENIED_STILL_BLOCKED_OK=0
if wait_http client-allowed exito 60; then
  ALLOWED_HTTP_OK=1
fi
if wait_http client-denied fallo 60; then
  DENIED_STILL_BLOCKED_OK=1
fi
kubectl -n "$NS" get networkpolicy web-default-deny web-allow-allowed

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check_eq() {
  local description="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s (esperado=%s, actual=%s)\n' \
      "$description" "$expected" "$actual"
    fail=1
  fi
}

WEB_READY="$(kubectl -n "$NS" get deployment web -o jsonpath='{.status.readyReplicas}')"
ENDPOINT_COUNT="$(ready_endpoints)"
check_eq "hay 3 réplicas web listas" "$WEB_READY" "3"
check_eq "web-svc tiene 3 endpoints Ready" "$ENDPOINT_COUNT" "3"
check_eq "client-allowed tenía HTTP antes de las políticas" "$BEFORE_ALLOWED_OK" "1"
check_eq "client-denied tenía HTTP antes de las políticas" "$BEFORE_DENIED_OK" "1"
check_eq "default-deny bloqueó a client-allowed" "$DENY_ALLOWED_BLOCKED_OK" "1"
check_eq "default-deny bloqueó a client-denied" "$DENY_DENIED_BLOCKED_OK" "1"
check_eq "la regla allow restauró HTTP para client-allowed" "$ALLOWED_HTTP_OK" "1"
check_eq "client-denied siguió bloqueado tras la regla allow" "$DENIED_STILL_BLOCKED_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
  echo "Si todos los clientes conservan acceso, el CNI puede no aplicar NetworkPolicy."
fi
exit "$fail"
