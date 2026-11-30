#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Observabilidad 05: Loki, LogQL y métricas de logs
#
# Uso: bash soluciones/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.answers.sh
# Requisitos: kubectl, python3, clúster con colector hacia Loki y svc monitoring/loki.
# Crea: taskflow-obs-logs, su app y un Pod helper propio; no modifica monitoring.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.sh"
WORK_DIR="/tmp/lab-observabilidad-loki"
NS="taskflow-obs-logs"
MONITORING_NS="monitoring"
HELPER="taskflow-loki-client"
LOKI_URL="http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/query_range"
RESPONSE_FILE="$WORK_DIR/loki-last-response.json"

QUERY_BASE='{namespace="taskflow-obs-logs"}'
QUERY_ERRORS='{namespace="taskflow-obs-logs"} | json | __error__="" | level="ERROR"'
QUERY_PATH_STATUS='{namespace="taskflow-obs-logs"} | json | __error__="" | path="/api/tasks" | status="500"'
QUERY_METRIC='sum by (level) (rate({namespace="taskflow-obs-logs"} | json | __error__="" [1m]))'

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
command -v python3 >/dev/null 2>&1 || die "python3 es necesario para validar JSON y valores numéricos"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"
kubectl get namespace "$MONITORING_NS" >/dev/null 2>&1 || die "no existe el namespace monitoring"
kubectl -n "$MONITORING_NS" get service loki >/dev/null 2>&1 \
  || die "no existe el Service compartido monitoring/loki"

if [[ ! -f "$WORK_DIR/log-generator.yaml" || ! -f "$WORK_DIR/consultas.logql" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

# $1=query, $2=start en ns, $3=end en ns. La salida es JSON, nunca un mensaje
# de éxito inventado: los validadores posteriores exigen status=success y datos.
loki_query() {
  local query="$1" start="$2" end="$3"
  kubectl -n "$NS" exec "$HELPER" -- \
    curl --silent --show-error --fail --max-time 15 --get "$LOKI_URL" \
    --data-urlencode "query=$query" \
    --data-urlencode "start=$start" \
    --data-urlencode "end=$end" \
    --data-urlencode "step=15" \
    --data-urlencode "limit=1000"
}

stream_entries() { # $1 = archivo JSON; imprime cantidad de entradas o falla
  python3 - "$1" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as archivo:
    payload = json.load(archivo)
if payload.get("status") != "success":
    sys.exit(1)
data = payload.get("data", {})
if data.get("resultType") != "streams":
    sys.exit(1)
entradas = sum(len(stream.get("values", [])) for stream in data.get("result", []))
if entradas <= 0:
    sys.exit(1)
print(entradas)
PY
}

matrix_total() { # $1 = archivo JSON; imprime suma de últimas muestras positivas
  python3 - "$1" <<'PY'
import json
import math
import sys

with open(sys.argv[1], encoding="utf-8") as archivo:
    payload = json.load(archivo)
if payload.get("status") != "success":
    sys.exit(1)
data = payload.get("data", {})
if data.get("resultType") != "matrix":
    sys.exit(1)
valores = []
for serie in data.get("result", []):
    # level proviene del JSON; no aceptamos una serie sin ese campo parseado.
    if serie.get("metric", {}).get("level") not in {"INFO", "WARN", "ERROR"}:
        sys.exit(1)
    muestras = serie.get("values", [])
    if not muestras:
        continue
    try:
        valor = float(muestras[-1][1])
    except (TypeError, ValueError, IndexError):
        sys.exit(1)
    if not math.isfinite(valor):
        sys.exit(1)
    valores.append(valor)
if not valores or not any(valor > 0 for valor in valores):
    sys.exit(1)
print(f"{sum(valores):.6f}")
PY
}

wait_for_streams() { # $1 = LogQL, $2 = timeout; imprime cantidad de entradas
  local query="$1" timeout="$2" now start end count=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    now="$(date +%s)"
    start="$((now - 300))000000000"
    end="${now}000000000"
    if loki_query "$query" "$start" "$end" >"$RESPONSE_FILE" 2>/dev/null \
      && count="$(stream_entries "$RESPONSE_FILE" 2>/dev/null)" \
      && (( count > 0 )); then
      printf '%s\n' "$count"
      return 0
    fi
    sleep 4
  done
  return 1
}

wait_for_matrix() { # $1 = LogQL métrico, $2 = timeout; imprime valor numérico
  local query="$1" timeout="$2" now start end total=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    now="$(date +%s)"
    start="$((now - 300))000000000"
    end="${now}000000000"
    if loki_query "$query" "$start" "$end" >"$RESPONSE_FILE" 2>/dev/null \
      && total="$(matrix_total "$RESPONSE_FILE" 2>/dev/null)"; then
      printf '%s\n' "$total"
      return 0
    fi
    sleep 4
  done
  return 1
}

step "Paso 1 — app periódica de JSON y ruido no JSON"
kubectl apply -f log-generator.yaml
kubectl -n "$NS" rollout status deployment/taskflow-log-generator --timeout=240s
kubectl -n "$NS" get deployment,pods -o wide
kubectl -n "$NS" logs deployment/taskflow-log-generator --tail=8

step "Paso 2 — helper propio para query_range (sin port-forward persistente)"
# Recrear sólo este helper evita reutilizar un Pod finalizado de una corrida anterior.
kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true --wait=true --timeout=60s
kubectl -n "$NS" run "$HELPER" \
  --image=curlimages/curl:8.10.1 \
  --restart=Never \
  --labels="app=taskflow-loki-client,app.kubernetes.io/part-of=taskflow-obs05" \
  --command -- sh -c 'sleep 21600'
kubectl -n "$NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s

step "Paso 3 — polling del selector base"
BASE_COUNT=0
if ! BASE_COUNT="$(wait_for_streams "$QUERY_BASE" 180)"; then
  die "Loki no devolvió entradas para $QUERY_BASE; revisá el colector y la label namespace"
fi
ok "query_range devolvió $BASE_COUNT entradas reales (JSON + ruido)"

step "Paso 4 — filtros sobre campos JSON"
ERROR_COUNT=0
PATH_STATUS_COUNT=0
ERROR_LOGS_OK=0
PATH_STATUS_LOGS_OK=0
if ERROR_COUNT="$(wait_for_streams "$QUERY_ERRORS" 120)"; then
  ERROR_LOGS_OK=1
fi
if PATH_STATUS_COUNT="$(wait_for_streams "$QUERY_PATH_STATUS" 120)"; then
  PATH_STATUS_LOGS_OK=1
fi
printf '  level=ERROR: %s entradas\n' "${ERROR_COUNT:-0}"
printf '  path=/api/tasks y status=500: %s entradas\n' "${PATH_STATUS_COUNT:-0}"

step "Paso 5 — métrica de logs sum by(level) con rate[1m]"
METRIC_TOTAL=""
METRIC_LOGS_OK=0
if METRIC_TOTAL="$(wait_for_matrix "$QUERY_METRIC" 180)"; then
  METRIC_LOGS_OK=1
fi
printf '  Suma de las tasas por level en la última muestra: %s logs/s\n' "${METRIC_TOTAL:-no disponible}"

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

READY_REPLICAS="$(kubectl -n "$NS" get deployment taskflow-log-generator \
  -o jsonpath='{.status.readyReplicas}')"
check_eq "el generador tiene 1 réplica Ready" "$READY_REPLICAS" "1"
check_eq "el selector base devolvió entradas" "$([[ "$BASE_COUNT" -gt 0 ]] && echo 1 || echo 0)" "1"
check_eq "el filtro level=ERROR devolvió entradas" "$ERROR_LOGS_OK" "1"
check_eq "los filtros path/status devolvieron entradas" "$PATH_STATUS_LOGS_OK" "1"
check_eq "rate por level devolvió valores numéricos positivos" "$METRIC_LOGS_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
