#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Observabilidad 07: OpenTelemetry, trazas y Tempo
# Módulo: 04_observabilidad
#
# Uso: bash soluciones/04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.answers.sh
# Requisitos: kubectl, clúster accesible, Tempo 3200/4318 y Grafana :80 en monitoring.
# Crea: taskflow-obs-tracing, un ConfigMap propio de datasource y un cliente temporal.
# No modifica Deployments/Services de Tempo o Grafana ni imprime credenciales.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.sh"
WORK_DIR="/tmp/lab-observabilidad-tracing"
NS="taskflow-obs-tracing"
APP="taskflow-obs07"
HELPER="taskflow-obs07-client"
DS_NAME="grafana-datasource-taskflow-obs07-tempo"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-tracing"
EXPECTED_NS="taskflow-obs-tracing"
EXPECTED_DS="grafana-datasource-taskflow-obs07-tempo"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$NS" == "$EXPECTED_NS" \
  && "$DS_NAME" == "$EXPECTED_DS" ]] || {
  echo "ERROR: objeto o ruta inesperada: $WORK_DIR / $NS / $DS_NAME" >&2
  exit 1
}

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/tracing-app.yaml" \
  || ! -f "$WORK_DIR/tempo-client.yaml" \
  || ! -f "$WORK_DIR/grafana-tempo-datasource.yaml" \
  || ! -f "$WORK_DIR/query_tempo.py" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

HELPER_ACTIVE=0
cleanup_helper() {
  if (( HELPER_ACTIVE )); then
    kubectl -n "$NS" delete pod "$HELPER" \
      --ignore-not-found=true --wait=false >/dev/null 2>&1 || true
  fi
}
trap cleanup_helper EXIT

step "Paso 0 — verificar el stack compartido sin modificarlo"
TEMPO_PORTS="$(kubectl -n monitoring get svc tempo \
  -o jsonpath='{.spec.ports[*].port}' 2>/dev/null || true)"
GRAFANA_PORTS="$(kubectl -n monitoring get svc monitoring-grafana \
  -o jsonpath='{.spec.ports[*].port}' 2>/dev/null || true)"
[[ " $TEMPO_PORTS " == *" 3200 "* && " $TEMPO_PORTS " == *" 4318 "* ]] \
  || die "tempo.monitoring.svc debe exponer API 3200 y OTLP HTTP 4318; puertos: ${TEMPO_PORTS:-ninguno}"
[[ " $GRAFANA_PORTS " == *" 80 "* ]] \
  || die "monitoring-grafana.monitoring.svc debe exponer HTTP 80"
TEMPO_READY="$(kubectl get \
  --raw='/api/v1/namespaces/monitoring/services/http:tempo:3200/proxy/ready' \
  2>/dev/null || true)"
[[ "$TEMPO_READY" == "ready" ]] \
  || die "Tempo no respondió ready por su API 3200"
printf '  Tempo compartido: ready en API/query 3200; OTLP HTTP/protobuf 4318.\n'
printf '  Grafana compartido: HTTP 80. No se consultan ni muestran credenciales.\n'

step "Paso 1 — aplicar la app instrumentada y esperar Ready"
kubectl apply -f tracing-app.yaml
kubectl -n "$NS" rollout status "deployment/$APP" --timeout=420s
kubectl -n "$NS" wait --for=condition=Ready pod -l "app=$APP" --timeout=120s
APP_POD="$(kubectl -n "$NS" get pods -l "app=$APP" \
  --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}')"
[[ -n "$APP_POD" ]] || die "no se encontró un Pod Running de $APP"
kubectl -n "$NS" get deployment,pod -l "app=$APP" -o wide

step "Paso 2 — capturar trace_id hexadecimal y order_id desde los logs"
TRACE_ID=""
ORDER_ID=""
TRACE_ID_OK=0
TRACE_LINE=""
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  TRACE_LINE="$(kubectl -n "$NS" logs "$APP_POD" --tail=200 2>/dev/null \
    | grep -F '"msg":"traza_exportada"' | tail -n 1 || true)"
  if [[ "$TRACE_LINE" =~ \"trace_id\":\"([0-9a-f]{32})\" ]]; then
    candidate_trace="${BASH_REMATCH[1]}"
    if [[ "$TRACE_LINE" =~ \"order_id\":\"(order-[0-9]+)\" ]]; then
      TRACE_ID="$candidate_trace"
      ORDER_ID="${BASH_REMATCH[1]}"
      TRACE_ID_OK=1
      break
    fi
  fi
  sleep 2
done
if (( TRACE_ID_OK )); then
  printf '  trace_id=%s\n  order_id=%s\n' "$TRACE_ID" "$ORDER_ID"
else
  echo "  No apareció un log traza_exportada válido dentro de 120 s." >&2
fi

step "Paso 3 — crear el cliente temporal y recuperar la traza con polling"
kubectl apply -f tempo-client.yaml
HELPER_ACTIVE=1
kubectl -n "$NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s
TRACE_QUERY_OK=0
QUERY_OUTPUT=""
if (( TRACE_ID_OK )); then
  deadline=$((SECONDS + 180))
  while (( SECONDS < deadline )); do
    # La stdlib del helper hace GET /api/traces/<id> en tempo:3200 y valida OTLP JSON.
    if QUERY_OUTPUT="$(kubectl -n "$NS" exec -i "$HELPER" -- \
      python3 - "$TRACE_ID" "$ORDER_ID" < query_tempo.py \
      2> tempo-query-last-error.txt)"; then
      TRACE_QUERY_OK=1
      break
    fi
    sleep 3
  done
fi
if (( TRACE_QUERY_OK )); then
  printf '%s\n' "$QUERY_OUTPUT" | sed 's/^/  /'
else
  echo "  Tempo no devolvió una traza completa y válida dentro del polling." >&2
  if [[ -s tempo-query-last-error.txt ]]; then
    sed 's/^/  Último estado: /' tempo-query-last-error.txt >&2
  fi
fi

step "Paso 4 — instalar y verificar el datasource propio de Grafana"
kubectl apply -f grafana-tempo-datasource.yaml
DS_LABEL="$(kubectl -n monitoring get configmap "$DS_NAME" \
  -o jsonpath='{.metadata.labels.grafana_datasource}' 2>/dev/null || true)"
DS_OWNER="$(kubectl -n monitoring get configmap "$DS_NAME" \
  -o jsonpath='{.metadata.labels.app\.kubernetes\.io/part-of}' 2>/dev/null || true)"
DS_DATA="$(kubectl -n monitoring get configmap "$DS_NAME" \
  -o jsonpath='{.data.taskflow-obs07-tempo\.yaml}' 2>/dev/null || true)"
DS_CONFIG_OK=0
if [[ "$DS_LABEL" == "1" && "$DS_OWNER" == "taskflow-obs07" ]] \
  && grep -Eq '^[[:space:]]*uid:[[:space:]]*taskflow-obs07-tempo[[:space:]]*$' <<<"$DS_DATA" \
  && grep -Eq '^[[:space:]]*type:[[:space:]]*tempo[[:space:]]*$' <<<"$DS_DATA" \
  && grep -Eq '^[[:space:]]*url:[[:space:]]*http://tempo\.monitoring\.svc:3200[[:space:]]*$' <<<"$DS_DATA" \
  && ! grep -Eiq '^[[:space:]]*(password|secureJsonData|basicAuth|token|authorization):' <<<"$DS_DATA"; then
  DS_CONFIG_OK=1
fi
# Muestra sólo metadatos; no vuelca el contenido ni credenciales de Grafana.
kubectl -n monitoring get configmap "$DS_NAME" --show-labels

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
      "$description" "$expected" "${actual:-<vacío>}"
    fail=1
  fi
}

SERVICE_NAME=""
SPAN_COUNT=""
BUSINESS_FLOW=""
QUERY_ORDER_ID=""
EVENT_COUNT=""
QUERY_TRACE_ID=""
if (( TRACE_QUERY_OK )); then
  while IFS='=' read -r key value; do
    case "$key" in
      service.name) SERVICE_NAME="$value" ;;
      span_count) SPAN_COUNT="$value" ;;
      taskflow.business.flow) BUSINESS_FLOW="$value" ;;
      taskflow.order.id) QUERY_ORDER_ID="$value" ;;
      event_count) EVENT_COUNT="$value" ;;
      trace_id) QUERY_TRACE_ID="$value" ;;
    esac
  done <<<"$QUERY_OUTPUT"
fi
READY_REPLICAS="$(kubectl -n "$NS" get deployment "$APP" \
  -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true)"

check_eq "el Deployment tiene una réplica Ready" "$READY_REPLICAS" "1"
check_eq "el log contiene trace_id de 32 caracteres hex" "$TRACE_ID_OK" "1"
check_eq "Tempo devolvió la traza completa por API 3200" "$TRACE_QUERY_OK" "1"
check_eq "la traza consultada coincide con el trace_id del log" "$QUERY_TRACE_ID" "$TRACE_ID"
check_eq "resource service.name es único para el lab" "$SERVICE_NAME" "taskflow-obs07"
check_eq "la traza tiene exactamente 3 spans" "$SPAN_COUNT" "3"
check_eq "el atributo de negocio está en el span raíz" "$BUSINESS_FLOW" "checkout"
check_eq "taskflow.order.id coincide con el log" "$QUERY_ORDER_ID" "$ORDER_ID"
check_eq "están los 4 eventos esperados" "$EVENT_COUNT" "4"
check_eq "el ConfigMap propio es un datasource Tempo válido en 3200" "$DS_CONFIG_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
  echo "El cliente temporal se elimina al salir; app y datasource quedan para explorar."
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
