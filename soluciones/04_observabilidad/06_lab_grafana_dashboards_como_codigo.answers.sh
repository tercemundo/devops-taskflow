#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Observabilidad 06: Grafana dashboards como código
#
# Uso: bash soluciones/04_observabilidad/06_lab_grafana_dashboards_como_codigo.answers.sh
# Requisitos: kubectl, python3, base64, Prometheus Operator y stack compartido.
# Crea: recursos propios en taskflow-obs-dashboards. Sólo lee el Secret Grafana.
# Nunca imprime admin-user/admin-password ni habilita traza de comandos.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/04_observabilidad/06_lab_grafana_dashboards_como_codigo.sh"
WORK_DIR="/tmp/lab-observabilidad-grafana"
NS="taskflow-obs-dashboards"
MONITORING_NS="monitoring"
HELPER="taskflow-obs06-api"
DASHBOARD_CM="taskflow-obs06-dashboard"
DASHBOARD_UID="taskflow-obs06"
DASHBOARD_TITLE="TaskFlow Obs06 - RPS y errores HTTP"
GRAFANA_BASE="http://monitoring-grafana.monitoring.svc.cluster.local"
PROMETHEUS_BASE="http://monitoring-kube-prometheus-prometheus.monitoring.svc.cluster.local:9090"
QUERY_RPS='sum(rate(taskflow_obs06_http_requests_total[1m]))'
QUERY_ERRORS='100 * sum(rate(taskflow_obs06_http_requests_total{status=~"5.."}[1m])) / sum(rate(taskflow_obs06_http_requests_total[1m]))'

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
command -v python3 >/dev/null 2>&1 || die "python3 es necesario para validar JSON y valores numéricos"
command -v base64 >/dev/null 2>&1 || die "base64 es necesario para leer el Secret sin imprimirlo"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"
kubectl get namespace "$MONITORING_NS" >/dev/null 2>&1 || die "no existe el namespace monitoring"
kubectl -n "$MONITORING_NS" get service monitoring-grafana \
  monitoring-kube-prometheus-prometheus >/dev/null 2>&1 \
  || die "faltan los Services compartidos de Grafana o Prometheus"
kubectl -n "$MONITORING_NS" get secret monitoring-grafana >/dev/null 2>&1 \
  || die "no existe el Secret monitoring/monitoring-grafana"
kubectl get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1 \
  || die "falta la CRD ServiceMonitor de Prometheus Operator"

if [[ ! -f "$WORK_DIR/app.yaml" || ! -f "$WORK_DIR/dashboard.json" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

# El código se ejecuta dentro del helper propio. Para basic, las credenciales
# llegan por stdin; no forman parte de argumentos, URLs, logs ni de la salida.
HTTP_GET_CODE='
import base64
import sys
import urllib.error
import urllib.request

base_url, path, auth = sys.argv[1:4]
headers = {"Accept": "application/json"}
if auth == "basic":
    user, separator, password = sys.stdin.buffer.read().partition(b"\n")
    if not separator:
        sys.exit(2)
    token = base64.b64encode(user + b":" + password).decode("ascii")
    headers["Authorization"] = "Basic " + token
request = urllib.request.Request(base_url + path, headers=headers)
try:
    with urllib.request.urlopen(request, timeout=15) as response:
        sys.stdout.buffer.write(response.read())
except urllib.error.HTTPError as exc:
    print(f"HTTP {exc.code}", file=sys.stderr)
    sys.exit(1)
except (urllib.error.URLError, TimeoutError):
    print("No se pudo completar la solicitud HTTP", file=sys.stderr)
    sys.exit(1)
'

api_get() { # $1=base, $2=path, $3=basic|none
  local base_url="$1" path="$2" auth="$3"
  if [[ "$auth" == "basic" ]]; then
    printf '%s\n%s' "$GRAFANA_USER" "$GRAFANA_PASSWORD" | \
      kubectl -n "$NS" exec -i "$HELPER" -- \
        python3 -c "$HTTP_GET_CODE" "$base_url" "$path" basic
  else
    kubectl -n "$NS" exec "$HELPER" -- \
      python3 -c "$HTTP_GET_CODE" "$base_url" "$path" none </dev/null
  fi
}

encode_query() {
  python3 - "$1" <<'PY'
import sys
import urllib.parse
print(urllib.parse.urlencode({"query": sys.argv[1]}))
PY
}

prometheus_query() {
  local encoded
  encoded="$(encode_query "$1")"
  api_get "$PROMETHEUS_BASE" "/api/v1/query?$encoded" none
}

wait_for_health() { # $1 = timeout
  local deadline=$((SECONDS + $1))
  while (( SECONDS < deadline )); do
    if api_get "$GRAFANA_BASE" /api/health basic >"$WORK_DIR/grafana-health.json" 2>/dev/null \
      && python3 - "$WORK_DIR/grafana-health.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as archivo:
    payload = json.load(archivo)
if payload.get("database") != "ok":
    sys.exit(1)
PY
    then
      return 0
    fi
    sleep 4
  done
  return 1
}

wait_for_dashboard() { # $1 = UID datasource esperado, $2 = timeout
  local expected_ds="$1" deadline=$((SECONDS + $2))
  while (( SECONDS < deadline )); do
    if api_get "$GRAFANA_BASE" "/api/dashboards/uid/$DASHBOARD_UID" basic \
      >"$WORK_DIR/grafana-dashboard-response.json" 2>/dev/null \
      && python3 - "$WORK_DIR/grafana-dashboard-response.json" "$expected_ds" \
        "$DASHBOARD_UID" "$DASHBOARD_TITLE" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as archivo:
    payload = json.load(archivo)
expected_ds, expected_uid, expected_title = sys.argv[2:5]
dashboard = payload.get("dashboard", {})
panels = dashboard.get("panels", [])
if dashboard.get("uid") != expected_uid or dashboard.get("title") != expected_title:
    sys.exit(1)
if len(panels) != 2:
    sys.exit(1)
for panel in panels:
    if panel.get("datasource", {}).get("uid") != expected_ds:
        sys.exit(1)
    targets = panel.get("targets", [])
    if not targets or not targets[0].get("expr"):
        sys.exit(1)
    if targets[0].get("datasource", {}).get("uid") != expected_ds:
        sys.exit(1)
print(len(panels))
PY
    then
      return 0
    fi
    sleep 4
  done
  return 1
}

prometheus_value() { # $1 = respuesta instantánea; imprime suma de últimas muestras
  python3 - "$1" <<'PY'
import json
import math
import sys

with open(sys.argv[1], encoding="utf-8") as archivo:
    payload = json.load(archivo)
if payload.get("status") != "success":
    sys.exit(1)
data = payload.get("data", {})
if data.get("resultType") != "vector":
    sys.exit(1)
valores = []
for serie in data.get("result", []):
    try:
        valor = float(serie["value"][1])
    except (KeyError, TypeError, ValueError, IndexError):
        sys.exit(1)
    if not math.isfinite(valor):
        sys.exit(1)
    valores.append(valor)
if not valores or not any(valor > 0 for valor in valores):
    sys.exit(1)
print(f"{sum(valores):.6f}")
PY
}

wait_for_prometheus() { # $1 = PromQL, $2 = timeout; imprime valor numérico
  local query="$1" deadline=$((SECONDS + $2)) value=""
  while (( SECONDS < deadline )); do
    if prometheus_query "$query" >"$WORK_DIR/prometheus-last-response.json" 2>/dev/null \
      && value="$(prometheus_value "$WORK_DIR/prometheus-last-response.json" 2>/dev/null)"; then
      printf '%s\n' "$value"
      return 0
    fi
    sleep 5
  done
  return 1
}

step "Paso 1 — app, métricas reales y ServiceMonitor"
kubectl apply -f app.yaml
kubectl -n "$NS" rollout status deployment/taskflow-obs06-app --timeout=240s
kubectl -n "$NS" get deployment,pods,service,servicemonitor -o wide

step "Paso 2 — helper propio y credenciales en variables ocultas"
kubectl -n "$NS" delete pod "$HELPER" --ignore-not-found=true --wait=true --timeout=60s
kubectl -n "$NS" run "$HELPER" \
  --image=python:3.12-alpine \
  --restart=Never \
  --labels="app=taskflow-obs06-api,app.kubernetes.io/part-of=taskflow-obs06" \
  --command -- sh -c 'sleep 21600'
kubectl -n "$NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s

# No mostrar estas asignaciones con set -x. El jsonpath viaja directo al decodificador.
GRAFANA_USER="$(kubectl -n "$MONITORING_NS" get secret monitoring-grafana \
  -o jsonpath='{.data.admin-user}' | base64 -d)"
GRAFANA_PASSWORD="$(kubectl -n "$MONITORING_NS" get secret monitoring-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d)"
[[ -n "$GRAFANA_USER" && -n "$GRAFANA_PASSWORD" ]] \
  || die "el Secret Grafana no contiene admin-user/admin-password utilizables"
trap 'unset GRAFANA_USER GRAFANA_PASSWORD' EXIT

step "Paso 3 — polling autenticado de /api/health"
HEALTH_OK=0
if wait_for_health 120; then
  HEALTH_OK=1
  ok "Grafana responde saludable; credenciales no mostradas"
fi

step "Paso 4 — descubrir el UID real del datasource Prometheus"
DATASOURCE_OK=0
DS_UID=""
if (( HEALTH_OK == 1 )) && api_get "$GRAFANA_BASE" /api/datasources basic \
  >"$WORK_DIR/grafana-datasources.json"; then
  if DS_UID="$(python3 - "$WORK_DIR/grafana-datasources.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as archivo:
    payload = json.load(archivo)
candidatos = [item for item in payload if item.get("type") == "prometheus" and item.get("uid")]
if not candidatos:
    sys.exit(1)
seleccionado = next((item for item in candidatos if item.get("isDefault")), None)
if seleccionado is None:
    seleccionado = next((item for item in candidatos if item.get("name", "").lower() == "prometheus"), candidatos[0])
print(seleccionado["uid"])
PY
  )"; then
    DATASOURCE_OK=1
  fi
fi
[[ "$DATASOURCE_OK" == "1" ]] || die "no se pudo descubrir un datasource Prometheus con UID"
ok "Datasource Prometheus seleccionado por UID (sin imprimir credenciales)"

step "Paso 5 — renderizar JSON y aplicar el ConfigMap etiquetado"
python3 - dashboard.json dashboard.rendered.json "$DS_UID" "$DASHBOARD_UID" "$DASHBOARD_TITLE" <<'PY'
import json
import sys

origen, destino, datasource_uid, dashboard_uid, dashboard_title = sys.argv[1:6]
with open(origen, encoding="utf-8") as archivo:
    dashboard = json.load(archivo)
reemplazos = [0]

def renderizar(nodo):
    if isinstance(nodo, dict):
        return {clave: renderizar(valor) for clave, valor in nodo.items()}
    if isinstance(nodo, list):
        return [renderizar(valor) for valor in nodo]
    if nodo == "__PROMETHEUS_UID__":
        reemplazos[0] += 1
        return datasource_uid
    return nodo

dashboard = renderizar(dashboard)
if reemplazos[0] == 0:
    sys.exit("no se encontró __PROMETHEUS_UID__")
if dashboard.get("uid") != dashboard_uid or dashboard.get("title") != dashboard_title:
    sys.exit("UID o título inesperado")
if len(dashboard.get("panels", [])) != 2:
    sys.exit("el dashboard debe tener exactamente dos paneles")
with open(destino, "w", encoding="utf-8") as archivo:
    json.dump(dashboard, archivo, ensure_ascii=False, indent=2)
    archivo.write("\n")
PY

kubectl -n "$NS" create configmap "$DASHBOARD_CM" \
  --from-file=taskflow-obs06.json=dashboard.rendered.json \
  --dry-run=client -o yaml \
  | kubectl label --local=true -f - grafana_dashboard=1 -o yaml \
  | kubectl apply -f -
kubectl -n "$NS" get configmap "$DASHBOARD_CM" --show-labels

step "Paso 6 — polling autenticado del dashboard provisionado"
DASHBOARD_OK=0
DASHBOARD_PANELS=0
if DASHBOARD_PANELS="$(wait_for_dashboard "$DS_UID" 180)"; then
  DASHBOARD_OK=1
  ok "UID/título/datasource verificados; paneles=$DASHBOARD_PANELS"
fi

# Ya no se necesita autenticación para las consultas directas a Prometheus.
unset GRAFANA_USER GRAFANA_PASSWORD

step "Paso 7 — polling de los dos PromQL hasta obtener números reales"
RPS_VALUE=""
ERROR_VALUE=""
RPS_OK=0
ERROR_RATE_OK=0
if RPS_VALUE="$(wait_for_prometheus "$QUERY_RPS" 240)"; then
  RPS_OK=1
fi
if ERROR_VALUE="$(wait_for_prometheus "$QUERY_ERRORS" 240)"; then
  ERROR_RATE_OK=1
fi
printf '  RPS último valor: %s\n' "${RPS_VALUE:-no disponible}"
printf '  Error rate último valor: %s %%\n' "${ERROR_VALUE:-no disponible}"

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

READY_REPLICAS="$(kubectl -n "$NS" get deployment taskflow-obs06-app \
  -o jsonpath='{.status.readyReplicas}')"
CM_LABEL="$(kubectl -n "$NS" get configmap "$DASHBOARD_CM" \
  -o jsonpath='{.metadata.labels.grafana_dashboard}' 2>/dev/null || true)"
check_eq "la app tiene 1 réplica Ready" "$READY_REPLICAS" "1"
check_eq "/api/health pasó con auth" "$HEALTH_OK" "1"
check_eq "se descubrió un UID Prometheus actual" "$DATASOURCE_OK" "1"
check_eq "el ConfigMap tiene grafana_dashboard=1" "$CM_LABEL" "1"
check_eq "el dashboard UID/título/datasource es válido" "$DASHBOARD_OK" "1"
check_eq "el dashboard tiene exactamente 2 paneles" "$DASHBOARD_PANELS" "2"
check_eq "RPS devolvió un número positivo" "$RPS_OK" "1"
check_eq "error rate devolvió un número positivo" "$ERROR_RATE_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
