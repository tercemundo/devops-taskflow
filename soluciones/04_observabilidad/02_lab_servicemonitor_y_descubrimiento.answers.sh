#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02: ServiceMonitor y descubrimiento real
# Módulo: 04_observabilidad
#
# Uso: bash soluciones/04_observabilidad/02_lab_servicemonitor_y_descubrimiento.answers.sh
# Requisitos: kubectl, python3 y Prometheus del stack compartido en monitoring.
# Crea sólo recursos del lab; nunca modifica la configuración del stack.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/04_observabilidad/02_lab_servicemonitor_y_descubrimiento.sh"
WORK_DIR="/tmp/lab-observabilidad-scrape"
NS="taskflow-obs-scrape"
APP_SVC="taskflow-scrape-svc"
SM_NAME="taskflow-scrape-discovery"
HELPER="taskflow-scrape-loadgen"
PROM_PROXY="/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy"
APP_PROXY="/api/v1/namespaces/taskflow-obs-scrape/services/taskflow-scrape-svc:8000/proxy"
UP_QUERY='up{namespace="taskflow-obs-scrape",job="taskflow-scrape-svc"}'
COUNTER_QUERY='sum(taskflow_scrape_requests_total{namespace="taskflow-obs-scrape",job="taskflow-scrape-svc"})'

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

for command_name in kubectl python3; do
  command -v "$command_name" >/dev/null 2>&1 \
    || die "$command_name no está instalado o no está en PATH"
done
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"
kubectl get namespace monitoring >/dev/null 2>&1 || die "falta el namespace monitoring"
kubectl get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1 \
  || die "falta la CRD ServiceMonitor"
kubectl -n monitoring get service monitoring-kube-prometheus-prometheus >/dev/null 2>&1 \
  || die "falta el Service compartido de Prometheus"

if [[ ! -f "$WORK_DIR/app.yaml" \
  || ! -f "$WORK_DIR/servicemonitor-scrape.yaml" \
  || ! -f "$WORK_DIR/load-generator.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

urlencode() {
  python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

app_metrics() {
  kubectl get --raw "$APP_PROXY/metrics"
}

prom_query() {
  local encoded
  encoded="$(urlencode "$1")"
  kubectl get --raw "$PROM_PROXY/api/v1/query?query=$encoded"
}

prom_value() {
  prom_query "$1" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
result = payload.get("data", {}).get("result", [])
if payload.get("status") == "success" and result:
    print(result[0].get("value", [None, ""])[1])
else:
    print("")
'
}

target_counts() { # imprime: targets_propios targets_UP
  kubectl get --raw "$PROM_PROXY/api/v1/targets?state=active" | python3 -c '
import json, sys
namespace, service = sys.argv[1:3]
payload = json.load(sys.stdin)
targets = payload.get("data", {}).get("activeTargets", [])
own = [t for t in targets
       if t.get("labels", {}).get("namespace") == namespace
       and t.get("labels", {}).get("job") == service]
up = [t for t in own if t.get("health") == "up"]
print(len(own), len(up))
' "$NS" "$APP_SVC"
}

ready_endpoints() {
  local ips
  ips="$(kubectl -n "$NS" get endpoints "$APP_SVC" \
    -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
  if [[ -z "${ips//[[:space:]]/}" ]]; then
    printf '0\n'
  else
    wc -w <<<"$ips"
  fi
}

wait_app_metrics() {
  local timeout="$1" metrics=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if metrics="$(app_metrics 2>/dev/null)" \
      && grep -q '^# TYPE taskflow_scrape_requests_total counter$' <<<"$metrics"; then
      printf '%s\n' "$metrics"
      return 0
    fi
    sleep 3
  done
  return 1
}

wait_target_absent() {
  local timeout="$1" counts="0 0" total=0 healthy=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    counts="$(target_counts 2>/dev/null || true)"
    if [[ "$counts" =~ ^([0-9]+)\ ([0-9]+)$ ]]; then
      total="${BASH_REMATCH[1]}"
      healthy="${BASH_REMATCH[2]}"
      (( total == 0 )) && return 0
    else
      # Un error del API no es evidencia de ausencia de targets.
      total=-1
      healthy=-1
    fi
    sleep 5
  done
  printf '  Timeout: targets propios=%s (0=ausentes, -1=API sin respuesta válida)\n' "$total" >&2
  return 1
}

wait_target_up() {
  local timeout="$1" counts="0 0" total=0 healthy=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    counts="$(target_counts 2>/dev/null || true)"
    read -r total healthy <<<"${counts:-0 0}"
    [[ "$total" =~ ^[0-9]+$ ]] || total=0
    [[ "$healthy" =~ ^[0-9]+$ ]] || healthy=0
    (( total >= 1 && healthy >= 1 )) && return 0
    sleep 5
  done
  printf '  Timeout: targets propios=%s, targets UP=%s\n' "$total" "$healthy" >&2
  return 1
}

wait_prom_above() { # $1=query, $2=umbral exclusivo, $3=timeout
  local query="$1" threshold="$2" timeout="$3" value=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    value="$(prom_value "$query" 2>/dev/null || true)"
    if [[ -n "$value" ]] && python3 -c \
      'import math, sys; value=float(sys.argv[1]); raise SystemExit(0 if math.isfinite(value) and value > float(sys.argv[2]) else 1)' \
      "$value" "$threshold"; then
      printf '%s\n' "$value"
      return 0
    fi
    sleep 5
  done
  printf '  Timeout esperando PromQL > %s; último valor=%s\n' "$threshold" "${value:-<vacío>}" >&2
  return 1
}

wait_prom_increase() { # $1=query, $2=valor base, $3=timeout
  local query="$1" before="$2" timeout="$3" value=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    value="$(prom_value "$query" 2>/dev/null || true)"
    if [[ -n "$value" ]] && python3 -c \
      'import math, sys; before=float(sys.argv[2]); value=float(sys.argv[1]); raise SystemExit(0 if math.isfinite(value) and value > before else 1)' \
      "$value" "$before"; then
      printf '%s\n' "$value"
      return 0
    fi
    sleep 5
  done
  printf '  Timeout esperando Counter > %s; último valor=%s\n' "$before" "${value:-<vacío>}" >&2
  return 1
}

cleanup_helper_best_effort() {
  kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true \
    --wait=true --timeout=90s >/dev/null 2>&1 || true
}
trap cleanup_helper_best_effort EXIT

step "Paso 1 — app anotada y endpoints Ready, todavía sin ServiceMonitor"
# Esta eliminación es exclusivamente del ServiceMonitor del lab y da una baseline
# repetible incluso si la respuesta ya se ejecutó antes.
kubectl -n monitoring delete servicemonitor "$SM_NAME" \
  --ignore-not-found=true --wait=true --timeout=90s
kubectl apply -f app.yaml
kubectl -n "$NS" rollout restart deployment/taskflow-scrape-app
kubectl -n "$NS" rollout status deployment/taskflow-scrape-app --timeout=300s
if ! APP_METRICS="$(wait_app_metrics 120)"; then
  die "el Service no expuso el Counter por /metrics"
fi
ENDPOINTS_READY="$(ready_endpoints)"
[[ "$ENDPOINTS_READY" =~ ^[0-9]+$ ]] && (( ENDPOINTS_READY >= 1 )) \
  || die "el Service no tiene endpoints Ready"
POD_SCRAPE_ANNOTATION="$(kubectl -n "$NS" get deployment taskflow-scrape-app \
  -o jsonpath='{.spec.template.metadata.annotations.prometheus\.io/scrape}')"
printf '%s\n' "$APP_METRICS" | grep -E '^# TYPE|^taskflow_scrape_requests_total'
kubectl -n "$NS" get service,endpoints "$APP_SVC"

step "Paso 2 — baseline: anotaciones presentes, target propio ausente"
wait_target_absent 180 \
  || die "hay un target propio pese a no existir el ServiceMonitor; revisá selectores ajenos"
BASELINE_COUNTS="$(target_counts)"
read -r BASELINE_TOTAL BASELINE_UP <<<"$BASELINE_COUNTS"
printf '  Anotación prometheus.io/scrape=%s; targets propios=%s\n' \
  "$POD_SCRAPE_ANNOTATION" "$BASELINE_TOTAL"

step "Paso 3 — aplicar ServiceMonitor y esperar target activo y saludable"
kubectl apply -f servicemonitor-scrape.yaml
wait_target_up 240 || die "Prometheus no descubrió un target UP para $NS/$APP_SVC"
TARGET_COUNTS="$(target_counts)"
read -r TARGET_TOTAL TARGET_UP <<<"$TARGET_COUNTS"
UP_VALUE="$(wait_prom_above "$UP_QUERY" 0 120)" \
  || die "no apareció up=1 para el ServiceMonitor"
printf '  Targets propios=%s, saludables=%s, up=%s\n' "$TARGET_TOTAL" "$TARGET_UP" "$UP_VALUE"

step "Paso 4 — tráfico moderado y crecimiento real del Counter scrapeado"
COUNTER_BEFORE="$(prom_value "$COUNTER_QUERY" 2>/dev/null || true)"
COUNTER_BEFORE="${COUNTER_BEFORE:-0}"
kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true --wait=true --timeout=90s
kubectl apply -f load-generator.yaml
kubectl -n "$NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s
COUNTER_AFTER="$(wait_prom_increase "$COUNTER_QUERY" "$COUNTER_BEFORE" 240)" \
  || die "el Counter no aumentó en Prometheus después de generar tráfico"
APP_METRICS_AFTER="$(app_metrics)"
DIRECT_COUNTER_AFTER="$(printf '%s\n' "$APP_METRICS_AFTER" | python3 -c '
import sys
for line in sys.stdin:
    if line.startswith("taskflow_scrape_requests_total{"):
        print(line.split()[-1])
        break
else:
    print("0")
')"
printf '  Counter en Prometheus: antes=%s, después=%s; valor directo=%s\n' \
  "$COUNTER_BEFORE" "$COUNTER_AFTER" "$DIRECT_COUNTER_AFTER"

step "Paso 5 — eliminar el generador de tráfico auxiliar"
kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true --wait=true --timeout=90s
trap - EXIT
if kubectl -n "$NS" get pod "$HELPER" >/dev/null 2>&1; then
  die "el helper $HELPER todavía existe"
fi
HELPER_DELETED=1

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

check_number_above() {
  local description="$1" actual="$2" threshold="$3"
  if python3 -c \
    'import math, sys; value=float(sys.argv[1]); raise SystemExit(0 if math.isfinite(value) and value > float(sys.argv[2]) else 1)' \
    "$actual" "$threshold" 2>/dev/null; then
    ok "$description ($actual > $threshold)"
  else
    printf '    \033[31mFALLA:\033[0m %s (actual=%s)\n' "$description" "$actual"
    fail=1
  fi
}

SERVICE_APP_LABEL="$(kubectl -n "$NS" get service "$APP_SVC" -o jsonpath='{.metadata.labels.app}')"
SERVICE_SCRAPE_LABEL="$(kubectl -n "$NS" get service "$APP_SVC" -o jsonpath='{.metadata.labels.scrape}')"
SERVICE_PORT_NAME="$(kubectl -n "$NS" get service "$APP_SVC" -o jsonpath='{.spec.ports[0].name}')"
SM_RELEASE="$(kubectl -n monitoring get servicemonitor "$SM_NAME" -o jsonpath='{.metadata.labels.release}')"
SM_NAMESPACE="$(kubectl -n monitoring get servicemonitor "$SM_NAME" -o jsonpath='{.spec.namespaceSelector.matchNames[0]}')"
SM_APP_LABEL="$(kubectl -n monitoring get servicemonitor "$SM_NAME" -o jsonpath='{.spec.selector.matchLabels.app}')"
SM_SCRAPE_LABEL="$(kubectl -n monitoring get servicemonitor "$SM_NAME" -o jsonpath='{.spec.selector.matchLabels.scrape}')"
SM_PORT="$(kubectl -n monitoring get servicemonitor "$SM_NAME" -o jsonpath='{.spec.endpoints[0].port}')"

check_eq "las anotaciones estaban presentes en la baseline" "$POD_SCRAPE_ANNOTATION" "true"
check_eq "sin ServiceMonitor no había target propio" "$BASELINE_TOTAL" "0"
check_number_above "el Service tenía endpoints Ready" "$ENDPOINTS_READY" 0
check_eq "el Service tiene la label app esperada" "$SERVICE_APP_LABEL" "taskflow-scrape-app"
check_eq "el Service tiene scrape=enabled" "$SERVICE_SCRAPE_LABEL" "enabled"
check_eq "el Service publica el puerto con nombre http" "$SERVICE_PORT_NAME" "http"
check_eq "el ServiceMonitor tiene release=monitoring" "$SM_RELEASE" "monitoring"
check_eq "namespaceSelector apunta al namespace del lab" "$SM_NAMESPACE" "$NS"
check_eq "el selector app coincide con el Service" "$SM_APP_LABEL" "$SERVICE_APP_LABEL"
check_eq "el selector scrape coincide con el Service" "$SM_SCRAPE_LABEL" "$SERVICE_SCRAPE_LABEL"
check_eq "el endpoint selecciona el puerto http" "$SM_PORT" "$SERVICE_PORT_NAME"
check_number_above "existe al menos un target activo" "$TARGET_TOTAL" 0
check_number_above "el target tiene health=up" "$TARGET_UP" 0
check_number_above "up confirma scrape saludable" "$UP_VALUE" 0
check_number_above "el Counter directo recibió tráfico" "$DIRECT_COUNTER_AFTER" 0
check_number_above "el Counter scrapeado superó su valor base" "$COUNTER_AFTER" "$COUNTER_BEFORE"
check_eq "el Pod auxiliar fue eliminado" "$HELPER_DELETED" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
