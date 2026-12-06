#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Observabilidad 03: PromQL, recording rules y SLO
# Módulo: 11_observabilidad
#
# Uso: bash soluciones/11_observabilidad/03_lab_promql_recording_rules_y_slo.answers.sh
# Requisitos: kubectl, python3 y kube-prometheus-stack con los Services del enunciado.
# Crea sólo taskflow-obs-slo y los objetos propios taskflow-slo-* en monitoring.
# Las consultas usan el service proxy de la API de Kubernetes; no hay port-forward.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/11_observabilidad/03_lab_promql_recording_rules_y_slo.sh"
WORK_DIR="/tmp/lab-observabilidad-slo"
NS="taskflow-obs-slo"
MON_NS="monitoring"
PROM_SVC="monitoring-kube-prometheus-prometheus"
AM_SVC="monitoring-kube-prometheus-alertmanager"
PROM_PROXY="/api/v1/namespaces/${MON_NS}/services/http:${PROM_SVC}:9090/proxy"
LAB_LABEL="observabilidad-03"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
command -v python3 >/dev/null 2>&1 || die "python3 no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"
kubectl get namespace "$MON_NS" >/dev/null 2>&1 \
  || die "no existe el namespace $MON_NS; no se instala el stack desde este lab"
kubectl -n "$MON_NS" get svc "$PROM_SVC" "$AM_SVC" >/dev/null 2>&1 \
  || die "faltan los Services Prometheus/Alertmanager indicados por el enunciado"
kubectl get crd prometheusrules.monitoring.coreos.com servicemonitors.monitoring.coreos.com \
  >/dev/null 2>&1 || die "faltan las CRDs PrometheusRule/ServiceMonitor"

if [[ ! -f "$WORK_DIR/slo-app.yaml" \
  || ! -f "$WORK_DIR/slo-load-generator.yaml" \
  || ! -f "$WORK_DIR/servicemonitor.yaml" \
  || ! -f "$WORK_DIR/prometheus-rule.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

# kubectl get --raw realiza GET autenticado a través del apiserver. El nombre
# http:<service>:<puerto> selecciona explícitamente el Service y su puerto.
prom_get() {
  kubectl get --raw="${PROM_PROXY}$1"
}

url_encode() {
  python3 -c 'import sys; from urllib.parse import quote; print(quote(sys.argv[1], safe=""))' "$1"
}

prom_query() {
  local query="$1" encoded
  encoded="$(url_encode "$query")"
  prom_get "/api/v1/query?query=${encoded}"
}

json_has_positive_value() {
  python3 - "$1" <<'PY'
import json
import math
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    results = payload["data"]["result"]
    values = [float(item["value"][1]) for item in results]
except (KeyError, IndexError, TypeError, ValueError, OSError, json.JSONDecodeError):
    sys.exit(1)
if not values or not any(math.isfinite(value) and value > 0 for value in values):
    sys.exit(1)
PY
}

json_first_value() {
  python3 - "$1" <<'PY'
import json
import math
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    value = float(payload["data"]["result"][0]["value"][1])
except (KeyError, IndexError, TypeError, ValueError, OSError, json.JSONDecodeError):
    sys.exit(1)
if not math.isfinite(value):
    sys.exit(1)
print(format(value, ".12g"))
PY
}

json_value_for_metric() {
  python3 - "$1" "$2" <<'PY'
import json
import math
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    for item in payload["data"]["result"]:
        if item.get("metric", {}).get("__name__") == sys.argv[2]:
            value = float(item["value"][1])
            if math.isfinite(value):
                print(format(value, ".12g"))
                break
    else:
        sys.exit(1)
except (KeyError, IndexError, TypeError, ValueError, OSError, json.JSONDecodeError):
    sys.exit(1)
PY
}

wait_for_raw_traffic() {
  local timeout="$1" deadline
  deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if prom_query "sum(taskflow_slo_http_requests_total{taskflow_lab=\"${LAB_LABEL}\"})" \
        > "$WORK_DIR/raw-total.json" 2>/dev/null \
      && json_has_positive_value "$WORK_DIR/raw-total.json" \
      && prom_query "sum(taskflow_slo_http_requests_total{taskflow_lab=\"${LAB_LABEL}\",status=\"500\"})" \
        > "$WORK_DIR/raw-errors.json" 2>/dev/null \
      && json_has_positive_value "$WORK_DIR/raw-errors.json"; then
      return 0
    fi
    sleep 5
  done
  return 1
}

wait_for_rules() {
  local timeout="$1" deadline
  deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if prom_get "/api/v1/rules" > "$WORK_DIR/prometheus-rules.json" 2>/dev/null \
      && python3 - "$WORK_DIR/prometheus-rules.json" <<'PY'
import json
import sys

required = {
    "taskflow_slo_requests_per_second",
    "taskflow_slo_errors_per_second",
    "taskflow_slo_error_ratio",
    "taskflow_slo_objective",
    "taskflow_slo_error_budget",
    "taskflow_slo_error_budget_consumed",
    "taskflow_slo_error_budget_remaining",
}
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    groups = payload["data"]["groups"]
    own_rules = {
        rule.get("name"): rule
        for group in groups
        if group.get("name") == "taskflow-slo.rules"
        for rule in group.get("rules", [])
    }
except (KeyError, TypeError, OSError, json.JSONDecodeError):
    sys.exit(1)
if not required.issubset(own_rules):
    sys.exit(1)
if any(rule.get("health") != "ok" or rule.get("lastError") for name, rule in own_rules.items() if name in required):
    sys.exit(1)
PY
    then
      return 0
    fi
    sleep 5
  done
  return 1
}

wait_for_recording_series() {
  local timeout="$1" deadline query
  deadline=$((SECONDS + timeout))
  query='{__name__=~"taskflow_slo_(requests_per_second|errors_per_second|error_ratio|objective|error_budget|error_budget_consumed|error_budget_remaining)"}'
  while (( SECONDS < deadline )); do
    if prom_query "$query" > "$WORK_DIR/recording-series.json" 2>/dev/null \
      && python3 - "$WORK_DIR/recording-series.json" <<'PY'
import json
import math
import sys

required = {
    "taskflow_slo_requests_per_second",
    "taskflow_slo_errors_per_second",
    "taskflow_slo_error_ratio",
    "taskflow_slo_objective",
    "taskflow_slo_error_budget",
    "taskflow_slo_error_budget_consumed",
    "taskflow_slo_error_budget_remaining",
}
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    found = {}
    for item in payload["data"]["result"]:
        name = item.get("metric", {}).get("__name__")
        if name in required:
            value = float(item["value"][1])
            if math.isfinite(value):
                found[name] = value
except (KeyError, IndexError, TypeError, ValueError, OSError, json.JSONDecodeError):
    sys.exit(1)
if not required.issubset(found):
    sys.exit(1)
PY
    then
      return 0
    fi
    sleep 5
  done
  return 1
}

step "Paso 1 — namespace, aplicación con counter propio y tráfico 9:1"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f slo-app.yaml
kubectl -n "$NS" rollout status deployment/taskflow-slo-app --timeout=240s
kubectl apply -f slo-load-generator.yaml
kubectl -n "$NS" rollout status deployment/taskflow-slo-load --timeout=180s
kubectl -n "$NS" get deploy,pods,svc -o wide

step "Paso 2 — ServiceMonitor real y PrometheusRule con release=monitoring"
kubectl apply -f servicemonitor.yaml -f prometheus-rule.yaml
kubectl -n "$MON_NS" get servicemonitor/taskflow-slo-app prometheusrule/taskflow-slo-rules

step "Paso 3 — esperar datos reales (no validar consultas vacías)"
TRAFFIC_OK=0
if wait_for_raw_traffic 240; then
  TRAFFIC_OK=1
  ok "el counter tiene requests 200 y 500 scrapeados por Prometheus"
else
  die "no aparecieron datos del counter; revisá ServiceMonitor, endpoints y el load generator"
fi

RULES_OK=0
if wait_for_rules 240; then
  RULES_OK=1
  ok "las siete recording rules están cargadas y saludables en /api/v1/rules"
else
  die "Prometheus no cargó las reglas taskflow-slo.rules saludables"
fi

RECORDING_OK=0
if wait_for_recording_series 240; then
  RECORDING_OK=1
  ok "las series taskflow_slo_* ya devuelven valores finitos"
else
  die "las recording rules todavía no tienen datos; esperá otra ventana y revisá el scrape"
fi

step "Paso 4 — leer series recording y comprobar el SLO"
RPS="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_requests_per_second)"
ERR_RPS="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_errors_per_second)"
ERROR_RATIO="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_error_ratio)"
OBJECTIVE="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_objective)"
ERROR_BUDGET="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_error_budget)"
CONSUMED="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_error_budget_consumed)"
REMAINING="$(json_value_for_metric "$WORK_DIR/recording-series.json" taskflow_slo_error_budget_remaining)"
printf '  RPS=%s, errores/s=%s, error_ratio=%s\n' "$RPS" "$ERR_RPS" "$ERROR_RATIO"
printf '  objetivo=%s, presupuesto=%s, consumido=%s, restante=%s\n' \
  "$OBJECTIVE" "$ERROR_BUDGET" "$CONSUMED" "$REMAINING"

CALC_OK=0
if python3 - "$RPS" "$ERR_RPS" "$ERROR_RATIO" "$OBJECTIVE" "$ERROR_BUDGET" "$CONSUMED" "$REMAINING" <<'PY'
import math
import sys

rps, err_rps, ratio, objective, budget, consumed, remaining = map(float, sys.argv[1:])
checks = [
    rps > 0,
    err_rps > 0,
    abs(ratio - err_rps / rps) <= 0.04,
    abs(objective - 0.90) <= 1e-9,
    abs(budget - (1 - objective)) <= 1e-9,
    abs(consumed - ratio / budget) <= 0.15,
    abs(remaining - (1 - consumed)) <= 0.15,
    0.03 <= ratio <= 0.20,
]
if not all(checks) or not all(math.isfinite(v) for v in (rps, err_rps, ratio, objective, budget, consumed, remaining)):
    sys.exit(1)
PY
then
  CALC_OK=1
  ok "error_ratio=errores/RPS y consumido=error_ratio/(1-objetivo) son coherentes"
else
  echo "  Los valores no cumplen la relación del SLO o la proporción 9:1 esperada." >&2
fi

step "Paso 5 — relacionar increase con rate y la ventana [2m]"
prom_query "sum(increase(taskflow_slo_http_requests_total{taskflow_lab=\"${LAB_LABEL}\"}[2m]))" \
  > "$WORK_DIR/increase-total.json"
prom_query "sum(increase(taskflow_slo_http_requests_total{taskflow_lab=\"${LAB_LABEL}\",status=\"500\"}[2m]))" \
  > "$WORK_DIR/increase-errors.json"
TOTAL_INCREASE="$(json_first_value "$WORK_DIR/increase-total.json")"
ERROR_INCREASE="$(json_first_value "$WORK_DIR/increase-errors.json")"
printf '  increase total[2m]=%s, increase 500[2m]=%s\n' "$TOTAL_INCREASE" "$ERROR_INCREASE"
INCREASE_OK=0
if python3 - "$TOTAL_INCREASE" "$ERROR_INCREASE" "$ERROR_RATIO" <<'PY'
import math
import sys

total, errors, ratio = map(float, sys.argv[1:])
if total <= 0 or errors <= 0 or not all(math.isfinite(v) for v in (total, errors, ratio)):
    sys.exit(1)
if abs(errors / total - ratio) > 0.08:
    sys.exit(1)
PY
then
  INCREASE_OK=1
  ok "increase[2m] produce una proporción de errores compatible con rate[2m]"
else
  echo "  increase y rate difieren más de la tolerancia; revisá reinicios y la ventana." >&2
fi
echo "  rate(m[2m]) es requests/segundo; increase(m[2m]) es requests en 120 s."
echo "  El presupuesto permitido es 1-0.90=0.10; consumido=error_ratio/0.10."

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
check_eq "se generaron datos 200/500 y se scrapearon" "$TRAFFIC_OK" "1"
check_eq "las reglas cargaron en /api/v1/rules" "$RULES_OK" "1"
check_eq "las siete series recording tienen datos" "$RECORDING_OK" "1"
check_eq "el cálculo del SLO y del error budget es coherente" "$CALC_OK" "1"
check_eq "increase y rate describen la misma proporción de error" "$INCREASE_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
