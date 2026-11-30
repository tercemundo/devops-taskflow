#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 02: startup, readiness y liveness probes
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/02_lab_sondas_probes_y_recursos.answers.sh
# Requisitos: kubectl y un clúster accesible por el kubeconfig activo.
# Crea: namespace taskflow-probes y todos sus recursos; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/02_lab_sondas_probes_y_recursos.sh"
WORK_DIR="/tmp/lab-k8s-probes"
NS="taskflow-probes"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/app-con-sondas.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

restarts() {
  kubectl -n "$NS" get pod "$1" -o jsonpath='{.status.containerStatuses[0].restartCount}'
}

container_id() {
  kubectl -n "$NS" get pod "$1" -o jsonpath='{.status.containerStatuses[0].containerID}'
}

ready_endpoints() {
  local ips
  ips="$(kubectl -n "$NS" get endpoints api-health-svc \
    -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
  if [[ -z "${ips//[[:space:]]/}" ]]; then
    printf '0\n'
  else
    wc -w <<<"$ips"
  fi
}

wait_container_ready() { # $1 = Pod, $2 = true/false, $3 = timeout
  local pod="$1" expected="$2" timeout="$3" current=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(kubectl -n "$NS" get pod "$pod" \
      -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null || true)"
    [[ "$current" == "$expected" ]] && return 0
    sleep 2
  done
  printf '  Timeout esperando ready=%s en %s (actual=%s)\n' "$expected" "$pod" "$current" >&2
  return 1
}

wait_for_endpoints() { # $1 = cantidad esperada, $2 = timeout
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

wait_for_restart() { # $1 = Pod, $2 = valor anterior, $3 = timeout
  local pod="$1" before="$2" timeout="$3" current=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(restarts "$pod" 2>/dev/null || true)"
    current="${current:-0}"
    (( current > before )) && return 0
    sleep 2
  done
  printf '  Timeout esperando reinicio de %s (antes=%s, actual=%s)\n' "$pod" "$before" "$current" >&2
  return 1
}

step "Paso 1 — aplicar y observar el arranque protegido por startupProbe"
kubectl apply -f app-con-sondas.yaml
# Partir siempre de Pods nuevos hace la respuesta repetible incluso después de
# haber provocado reinicios por liveness en una ejecución anterior.
kubectl -n "$NS" rollout restart deployment/api-health-demo
echo "  Estado inmediatamente después de aplicar (las imágenes pueden tardar en descargarse):"
kubectl -n "$NS" get pods -l app=api-health-demo -o wide || true
kubectl -n "$NS" rollout status deployment/api-health-demo --timeout=300s
kubectl -n "$NS" get pods,endpoints -l app=api-health-demo -o wide

mapfile -t PODS < <(kubectl -n "$NS" get pods -l app=api-health-demo \
  --sort-by=.metadata.name \
  -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}')
(( ${#PODS[@]} == 2 )) || die "se esperaban 2 Pods y se encontraron ${#PODS[@]}"
POD1="${PODS[0]}"
POD2="${PODS[1]}"
INITIAL_RESTARTS_OK=1
for pod in "${PODS[@]}"; do
  [[ "$(restarts "$pod")" == "0" ]] || INITIAL_RESTARTS_OK=0
done
STARTUP_PATH="$(kubectl -n "$NS" get deploy api-health-demo \
  -o jsonpath='{.spec.template.spec.containers[0].startupProbe.httpGet.path}')"

step "Paso 2 — readiness: quitar $POD1 del Service sin reiniciarlo"
POD1_RESTARTS_BEFORE="$(restarts "$POD1")"
POD1_UID="$(kubectl -n "$NS" get pod "$POD1" -o jsonpath='{.metadata.uid}')"
INITIAL_ENDPOINTS="$(ready_endpoints)"
kubectl -n "$NS" exec "$POD1" -- touch /tmp/unhealthy
wait_container_ready "$POD1" false 60 || die "readiness no marcó el Pod como no listo"
wait_for_endpoints 1 60 || die "el Service no retiró el endpoint del Pod no listo"
READINESS_RESTARTS="$(restarts "$POD1")"
READINESS_ENDPOINTS="$(ready_endpoints)"
READINESS_PHASE="$(kubectl -n "$NS" get pod "$POD1" -o jsonpath='{.status.phase}')"
kubectl -n "$NS" get pod "$POD1"
kubectl -n "$NS" get endpoints api-health-svc
kubectl -n "$NS" describe pod "$POD1" | grep -E 'Readiness|Unhealthy' | tail -8 || true

step "Paso 3 — recuperar readiness"
kubectl -n "$NS" exec "$POD1" -- rm -f /tmp/unhealthy
wait_container_ready "$POD1" true 60 || die "el Pod no volvió a estar listo"
wait_for_endpoints 2 60 || die "el Service no recuperó los 2 endpoints"
RECOVERED_RESTARTS="$(restarts "$POD1")"
RECOVERED_ENDPOINTS="$(ready_endpoints)"
POD1_UID_AFTER="$(kubectl -n "$NS" get pod "$POD1" -o jsonpath='{.metadata.uid}')"

step "Paso 4 — liveness: reiniciar el contenedor de $POD2"
POD2_RESTARTS_BEFORE="$(restarts "$POD2")"
POD2_UID="$(kubectl -n "$NS" get pod "$POD2" -o jsonpath='{.metadata.uid}')"
POD2_CONTAINER_BEFORE="$(container_id "$POD2")"
kubectl -n "$NS" exec "$POD2" -- touch /tmp/deadlock
wait_for_restart "$POD2" "$POD2_RESTARTS_BEFORE" 120 || die "liveness no reinició el contenedor"
kubectl -n "$NS" wait --for=condition=Ready "pod/$POD2" --timeout=180s
POD2_RESTARTS_AFTER="$(restarts "$POD2")"
POD2_UID_AFTER="$(kubectl -n "$NS" get pod "$POD2" -o jsonpath='{.metadata.uid}')"
POD2_CONTAINER_AFTER="$(container_id "$POD2")"
kubectl -n "$NS" get pod "$POD2"
kubectl -n "$NS" describe pod "$POD2" | sed -n '/Events/,$p' | tail -20
echo "  Logs del contenedor anterior (si el runtime los conserva):"
kubectl -n "$NS" logs "$POD2" --previous --tail=10 2>/dev/null | sed 's/^/    /' || true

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

LIVENESS_RESTART_OK=0
(( POD2_RESTARTS_AFTER == POD2_RESTARTS_BEFORE + 1 )) && LIVENESS_RESTART_OK=1
CONTAINER_CHANGED_OK=0
[[ -n "$POD2_CONTAINER_AFTER" && "$POD2_CONTAINER_AFTER" != "$POD2_CONTAINER_BEFORE" ]] \
  && CONTAINER_CHANGED_OK=1

check_eq "startupProbe protege /health/startup" "$STARTUP_PATH" "/health/startup"
check_eq "los 2 Pods arrancaron sin reinicios" "$INITIAL_RESTARTS_OK" "1"
check_eq "inicialmente había 2 endpoints" "$INITIAL_ENDPOINTS" "2"
check_eq "readiness dejó 1 solo endpoint" "$READINESS_ENDPOINTS" "1"
check_eq "readiness no reinició el contenedor" "$READINESS_RESTARTS" "$POD1_RESTARTS_BEFORE"
check_eq "el Pod no listo siguió Running" "$READINESS_PHASE" "Running"
check_eq "al recuperarse volvieron los 2 endpoints" "$RECOVERED_ENDPOINTS" "2"
check_eq "la recuperación tampoco reinició ni recreó el Pod" \
  "$RECOVERED_RESTARTS/$POD1_UID_AFTER" "$POD1_RESTARTS_BEFORE/$POD1_UID"
check_eq "liveness produjo exactamente un reinicio" "$LIVENESS_RESTART_OK" "1"
check_eq "liveness mantuvo el mismo Pod" "$POD2_UID_AFTER" "$POD2_UID"
check_eq "liveness creó un contenedor nuevo" "$CONTAINER_CHANGED_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
