#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01: métricas, Loki y caos controlado
# Módulo: 04_observabilidad
#
# Uso: bash soluciones/04_observabilidad/01_lab_metricas_prometheus_y_caos.answers.sh
# Requisitos: kubectl, python3 y el stack compartido en monitoring.
# Crea sólo recursos del lab; nunca modifica la configuración del stack.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/04_observabilidad/01_lab_metricas_prometheus_y_caos.sh"
WORK_DIR="/tmp/lab-observabilidad"
NS="taskflow-obs"
MONITORING_NS="monitoring"
APP_SVC="taskflow-metrics-svc"
SM_NAME="taskflow-obs-servicemonitor"
RULE_NAME="taskflow-alerts"
HELPER="taskflow-loadgen"
PROM_PROXY="/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy"
AM_PROXY="/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-alertmanager:9093/proxy"
LOKI_PROXY="/api/v1/namespaces/monitoring/services/loki:3100/proxy"
APP_PROXY="/api/v1/namespaces/taskflow-obs/services/taskflow-metrics-svc:8000/proxy"
ERROR_RATE_QUERY='sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc",status="500"}[2m])) / sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc"}[2m]))'
P95_QUERY='histogram_quantile(0.95, sum by (le) (rate(taskflow_http_duration_seconds_bucket{namespace="taskflow-obs",job="taskflow-metrics-svc"}[2m])))'
TOTAL_QUERY='sum(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc"})'
FIRING_QUERY='ALERTS{alertname="TaskFlowHighErrorRate",alertstate="firing",lab="taskflow-obs"}'

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

for command_name in kubectl python3; do
  command -v "$command_name" >/dev/null 2>&1 \
    || die "$command_name no está instalado o no está en PATH"
done
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"
kubectl get namespace monitoring >/dev/null 2>&1 || die "falta el namespace monitoring"
kubectl get crd servicemonitors.monitoring.coreos.com prometheusrules.monitoring.coreos.com \
  >/dev/null 2>&1 || die "faltan las CRDs ServiceMonitor/PrometheusRule"
for service_name in \
  monitoring-kube-prometheus-prometheus \
  monitoring-kube-prometheus-alertmanager \
  monitoring-grafana \
  loki; do
  kubectl -n monitoring get service "$service_name" >/dev/null 2>&1 \
    || die "falta el Service compartido monitoring/$service_name"
done

if [[ ! -f "$WORK_DIR/metrics-generator.yaml" \
  || ! -f "$WORK_DIR/servicemonitor-taskflow.yaml" \
  || ! -f "$WORK_DIR/load-generator.yaml" \
  || ! -f "$WORK_DIR/prometheus-rule-taskflow.yaml" ]]; then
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

prom_result_count() {
  prom_query "$1" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
if payload.get("status") != "success":
    print(0)
else:
    print(len(payload.get("data", {}).get("result", [])))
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

alertmanager_count() {
  kubectl get --raw "$AM_PROXY/api/v2/alerts" | python3 -c '
import json, sys
alerts = json.load(sys.stdin)
matching = [a for a in alerts
            if a.get("labels", {}).get("alertname") == "TaskFlowHighErrorRate"
            and a.get("labels", {}).get("lab") == "taskflow-obs"
            and a.get("status", {}).get("state") == "active"]
print(len(matching))
'
}

loki_error_count() {
  local query='{namespace="taskflow-obs"} | json | level="ERROR"'
  local encoded end start
  encoded="$(urlencode "$query")"
  end="$(python3 -c 'import time; print(time.time_ns())')"
  start=$((end - 900000000000))
  kubectl get --raw "$LOKI_PROXY/loki/api/v1/query_range?query=$encoded&start=$start&end=$end&limit=20&direction=backward" \
    | python3 -c '
import json, sys
payload = json.load(sys.stdin)
if payload.get("status") != "success":
    print(0)
else:
    print(sum(len(stream.get("values", []))
              for stream in payload.get("data", {}).get("result", [])))
'
}

wait_app_metrics() {
  local timeout="$1" metrics=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if metrics="$(app_metrics 2>/dev/null)" \
      && grep -q '^# TYPE taskflow_http_requests_total counter$' <<<"$metrics" \
      && grep -q '^# TYPE taskflow_http_duration_seconds histogram$' <<<"$metrics"; then
      printf '%s\n' "$metrics"
      return 0
    fi
    sleep 3
  done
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

wait_prom_results() {
  local query="$1" timeout="$2" count=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    count="$(prom_result_count "$query" 2>/dev/null || true)"
    [[ "$count" =~ ^[0-9]+$ ]] || count=0
    (( count >= 1 )) && { printf '%s\n' "$count"; return 0; }
    sleep 5
  done
  return 1
}

wait_loki_errors() {
  local timeout="$1" count=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    count="$(loki_error_count 2>/dev/null || true)"
    [[ "$count" =~ ^[0-9]+$ ]] || count=0
    (( count >= 1 )) && { printf '%s\n' "$count"; return 0; }
    sleep 5
  done
  return 1
}

wait_alertmanager() {
  local timeout="$1" count=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    count="$(alertmanager_count 2>/dev/null || true)"
    [[ "$count" =~ ^[0-9]+$ ]] || count=0
    (( count >= 1 )) && { printf '%s\n' "$count"; return 0; }
    sleep 5
  done
  return 1
}

cleanup_helper_best_effort() {
  kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true \
    --wait=true --timeout=90s >/dev/null 2>&1 || true
}
trap cleanup_helper_best_effort EXIT

step "Paso 1 — app instrumentada con stdlib, sin pip ni instalación en runtime"
kubectl apply -f metrics-generator.yaml
# Un rollout nuevo reinicia los contadores y hace repetible la respuesta.
kubectl -n "$NS" rollout restart deployment/taskflow-metrics-app
kubectl -n "$NS" rollout status deployment/taskflow-metrics-app --timeout=300s
if ! APP_METRICS="$(wait_app_metrics 120)"; then
  die "el Service no expuso un Counter y un Histogram válidos por /metrics"
fi
printf '%s\n' "$APP_METRICS" | grep -E '^# TYPE taskflow_|^taskflow_http_requests_total' | head -8

step "Paso 2 — descubrimiento real mediante ServiceMonitor release=monitoring"
kubectl apply -f servicemonitor-taskflow.yaml
wait_target_up 240 || die "Prometheus no obtuvo un target activo y UP para $NS/$APP_SVC"
TARGET_COUNTS="$(target_counts)"
read -r TARGET_TOTAL TARGET_UP <<<"$TARGET_COUNTS"
printf '  Targets propios=%s, saludables=%s\n' "$TARGET_TOTAL" "$TARGET_UP"
UP_VALUE="$(wait_prom_above 'up{namespace="taskflow-obs",job="taskflow-metrics-svc"}' 0 120)" \
  || die "la métrica up del target no quedó disponible"

step "Paso 3 — regla propia y tráfico moderado con 25 % de errores deterministas"
kubectl apply -f prometheus-rule-taskflow.yaml
kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true --wait=true --timeout=90s
kubectl apply -f load-generator.yaml
kubectl -n "$NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s
# No se da por hecho que Ready equivale a "ya hubo un error": se espera el
# Counter 500 directo para que una serie vieja de Prometheus no valide el paso.
APP_ERRORS=0
APP_METRICS_AFTER=""
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  APP_METRICS_AFTER="$(app_metrics 2>/dev/null || true)"
  APP_ERRORS="$(printf '%s\n' "$APP_METRICS_AFTER" | python3 -c '
import sys
for line in sys.stdin:
    if line.startswith("taskflow_http_requests_total{") and "status=\"500\"" in line:
        print(line.split()[-1])
        break
else:
    print("0")
')"
  if python3 -c 'import sys; raise SystemExit(0 if float(sys.argv[1]) > 0 else 1)' \
    "$APP_ERRORS" 2>/dev/null; then
    break
  fi
  sleep 3
done
python3 -c 'import sys; raise SystemExit(0 if float(sys.argv[1]) > 0 else 1)' \
  "$APP_ERRORS" 2>/dev/null || die "el helper no produjo ningún HTTP 500 directo"
PROM_TOTAL="$(wait_prom_above "$TOTAL_QUERY" 0 180)" \
  || die "Prometheus no observó incrementos del Counter"

step "Paso 4 — PromQL de error rate y P95 con agregación por le"
ERROR_RATE="$(wait_prom_above "$ERROR_RATE_QUERY" 0.10 300)" \
  || die "el error rate no superó 0.10 con tráfico controlado"
P95="$(wait_prom_above "$P95_QUERY" 0 180)" \
  || die "histogram_quantile no devolvió un P95 positivo"
printf '  Error rate=%s (esperado > 0.10); P95=%s s\n' "$ERROR_RATE" "$P95"

step "Paso 5 — logs JSON de errores en Loki"
LOKI_ERRORS="$(wait_loki_errors 240)" \
  || die "Loki no devolvió logs con | json | level=\"ERROR\""
printf '  Muestras de error encontradas en la ventana consultada: %s\n' "$LOKI_ERRORS"

step "Paso 6 — alerta firing en Prometheus y activa en Alertmanager"
FIRING_COUNT="$(wait_prom_results "$FIRING_QUERY" 360)" \
  || die "TaskFlowHighErrorRate no llegó a firing dentro del timeout"
AM_ALERTS="$(wait_alertmanager 180)" \
  || die "Alertmanager no recibió TaskFlowHighErrorRate en estado activo"
printf '  Series ALERTS firing=%s; alertas activas en Alertmanager=%s\n' "$FIRING_COUNT" "$AM_ALERTS"

step "Paso 7 — eliminar el generador de tráfico auxiliar"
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

SCHEMA_OK=0
if grep -q '^taskflow_http_duration_seconds_bucket{le="+Inf"} ' <<<"$APP_METRICS_AFTER" \
  && grep -q '^taskflow_http_duration_seconds_sum ' <<<"$APP_METRICS_AFTER" \
  && grep -q '^taskflow_http_duration_seconds_count ' <<<"$APP_METRICS_AFTER"; then
  SCHEMA_OK=1
fi
SM_RELEASE="$(kubectl -n monitoring get servicemonitor "$SM_NAME" \
  -o jsonpath='{.metadata.labels.release}')"
SM_NAMESPACE="$(kubectl -n monitoring get servicemonitor "$SM_NAME" \
  -o jsonpath='{.spec.namespaceSelector.matchNames[0]}')"
RULE_RELEASE="$(kubectl -n monitoring get prometheusrule "$RULE_NAME" \
  -o jsonpath='{.metadata.labels.release}')"

check_eq "Counter, Histogram y bucket +Inf están expuestos" "$SCHEMA_OK" "1"
check_number_above "la app registró errores HTTP 500 reales" "$APP_ERRORS" 0
check_number_above "Prometheus registró el Counter" "$PROM_TOTAL" 0
check_eq "el ServiceMonitor selecciona el namespace del lab" "$SM_NAMESPACE" "$NS"
check_eq "el ServiceMonitor tiene release=monitoring" "$SM_RELEASE" "monitoring"
check_eq "la PrometheusRule tiene release=monitoring" "$RULE_RELEASE" "monitoring"
check_number_above "hay al menos un target activo" "$TARGET_TOTAL" 0
check_number_above "hay al menos un target saludable" "$TARGET_UP" 0
check_number_above "up confirma scrape saludable" "$UP_VALUE" 0
check_number_above "error rate superior al 10 %" "$ERROR_RATE" 0.10
check_number_above "P95 calculado con sum by (le)" "$P95" 0
check_number_above "LogQL encontró errores JSON" "$LOKI_ERRORS" 0
check_number_above "la alerta está firing en Prometheus" "$FIRING_COUNT" 0
check_number_above "la alerta está activa en Alertmanager" "$AM_ALERTS" 0
check_eq "el Pod auxiliar fue eliminado" "$HELPER_DELETED" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
