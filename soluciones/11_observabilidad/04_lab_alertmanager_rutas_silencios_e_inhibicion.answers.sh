#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Observabilidad 04: Alertmanager
# Módulo: 11_observabilidad
#
# Uso: bash soluciones/11_observabilidad/04_lab_alertmanager_rutas_silencios_e_inhibicion.answers.sh
# Requisitos: kubectl, python3 y kube-prometheus-stack con los Services del enunciado.
# No envía notificaciones: todos los receivers del manifiesto son no-op.
# GET usa service proxy; POST/DELETE usa un helper curl propio y nombrado.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/11_observabilidad/04_lab_alertmanager_rutas_silencios_e_inhibicion.sh"
WORK_DIR="/tmp/lab-observabilidad-alertmanager"
NS="taskflow-obs-alerts"
MON_NS="monitoring"
PROM_SVC="monitoring-kube-prometheus-prometheus"
AM_SVC="monitoring-kube-prometheus-alertmanager"
PROM_PROXY="/api/v1/namespaces/${MON_NS}/services/http:${PROM_SVC}:9090/proxy"
AM_PROXY="/api/v1/namespaces/${MON_NS}/services/http:${AM_SVC}:9093/proxy"
AM_ALERTS_PATH="/api/v2/alerts?active=true&silenced=true&inhibited=true&unprocessed=true"
AM_URL="http://${AM_SVC}:9093"
HELPER="taskflow-obs-alertmanager-curl"
SILENCE_FILE="$WORK_DIR/silence-ids"
LAB_LABEL="observabilidad-04"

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
kubectl get crd prometheusrules.monitoring.coreos.com alertmanagerconfigs.monitoring.coreos.com \
  >/dev/null 2>&1 || die "faltan las CRDs PrometheusRule/AlertmanagerConfig"

if [[ ! -f "$WORK_DIR/namespace.yaml" \
  || ! -f "$WORK_DIR/prometheus-rule.yaml" \
  || ! -f "$WORK_DIR/alertmanager-config.yaml" \
  || ! -f "$WORK_DIR/curl-helper.yaml" ]]; then
  # El setup reinicia WORK_DIR: nunca debe descartar IDs que todavía podrían
  # ser necesarios para borrar silencios propios en una ejecución posterior.
  [[ ! -f "$SILENCE_FILE" ]] \
    || die "faltan manifiestos pero existe $SILENCE_FILE; conservá ese estado y restaurá el setup antes de continuar"
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

prom_get() {
  kubectl get --raw="${PROM_PROXY}$1"
}

am_get() {
  kubectl get --raw="${AM_PROXY}$1"
}

url_encode() {
  python3 -c 'import sys; from urllib.parse import quote; print(quote(sys.argv[1], safe=""))' "$1"
}

prom_query() {
  local query="$1" encoded
  encoded="$(url_encode "$query")"
  prom_get "/api/v1/query?query=${encoded}"
}

valid_silence_id() {
  # El ID se interpola en una ruta: nunca aceptar '/', espacios ni texto JSON.
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]{7,}$ ]]
}

start_helper() {
  # Es un Pod propio, no un port-forward. Reiniciarlo evita reutilizar un Pod
  # terminado de una ejecución anterior; cleanup vuelve a borrarlo con wait.
  kubectl -n "$MON_NS" delete pod "$HELPER" \
    --ignore-not-found=true --wait=true --timeout=60s >/dev/null
  kubectl apply -f curl-helper.yaml >/dev/null
  kubectl -n "$MON_NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s
}

am_curl_post() {
  local path="$1" body="$2"
  printf '%s' "$body" | kubectl -n "$MON_NS" exec -i "$HELPER" -- \
    curl --silent --show-error --fail-with-body \
    --connect-timeout 5 --max-time 30 \
    --request POST --header 'Content-Type: application/json' \
    --data-binary @- "${AM_URL}${path}"
}

am_http_status() {
  local method="$1" path="$2"
  kubectl -n "$MON_NS" exec "$HELPER" -- \
    curl --silent --show-error --connect-timeout 5 --max-time 20 \
    --output /dev/null --write-out '%{http_code}' \
    --request "$method" "${AM_URL}${path}"
}

assert_own_silence() {
  python3 - "$1" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        silence = json.load(stream)
except (OSError, json.JSONDecodeError):
    sys.exit(1)
comment = silence.get("comment", "")
if silence.get("createdBy") != "taskflow-observabilidad-04":
    sys.exit(1)
if not comment.startswith("Silencio acotado sólo para la crítica del lab; taskflow-observabilidad-04-"):
    sys.exit(1)
PY
}

wait_silence_gone() {
  local id="$1" code deadline
  deadline=$((SECONDS + 60))
  while (( SECONDS < deadline )); do
    if ! code="$(am_http_status GET "/api/v2/silence/${id}")"; then
      return 1
    fi
    case "$code" in
      404)
        return 0
        ;;
      200)
        # Alertmanager suele conservar el objeto con estado expired tras DELETE;
        # no exigir 404, que sólo corresponde a un objeto ya inexistente.
        if am_get "/api/v2/silence/${id}" > "$WORK_DIR/silence-${id}.json" 2>/dev/null \
          && python3 - "$WORK_DIR/silence-${id}.json" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        silence = json.load(stream)
except (OSError, json.JSONDecodeError):
    sys.exit(1)
if silence.get("status", {}).get("state") != "expired":
    sys.exit(1)
PY
        then
          return 0
        fi
        ;;
      *)
        return 1
        ;;
    esac
    sleep 2
  done
  return 1
}

delete_silence_by_id() {
  local id="$1" code lookup
  valid_silence_id "$id" || die "ID de silencio inválido en estado local; no se borra nada"
  if ! lookup="$(am_http_status GET "/api/v2/silence/${id}")"; then
    return 1
  fi
  case "$lookup" in
    404)
      return 0
      ;;
    200)
      if ! am_get "/api/v2/silence/${id}" > "$WORK_DIR/silence-${id}.json" 2>/dev/null \
        || ! assert_own_silence "$WORK_DIR/silence-${id}.json"; then
        echo "  El ID $id no tiene autoría/comentario de este lab; no se borra." >&2
        return 1
      fi
      ;;
    *)
      return 1
      ;;
  esac
  if ! code="$(am_http_status DELETE "/api/v2/silence/${id}")"; then
    return 1
  fi
  case "$code" in
    200|204|404) ;;
    *) echo "  Alertmanager respondió HTTP $code al borrar el silencio propio." >&2; return 1 ;;
  esac
  wait_silence_gone "$id"
}

delete_recorded_silences() {
  [[ -f "$SILENCE_FILE" ]] || return 0
  local id
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    valid_silence_id "$id" || die "ID inválido en $SILENCE_FILE; no se toca ningún silencio"
    delete_silence_by_id "$id" \
      || die "no se pudo eliminar el silencio propio registrado; se conserva su ID para reintentar"
  done < "$SILENCE_FILE"
  : > "$SILENCE_FILE"
}

wait_for_rules() {
  local timeout="$1" deadline
  deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if prom_get "/api/v1/rules" > "$WORK_DIR/prometheus-rules.json" 2>/dev/null \
      && python3 - "$WORK_DIR/prometheus-rules.json" <<'PY'
import json
import sys

required = {"TaskFlowObsCritical", "TaskFlowObsWarning"}
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    rules = {
        rule.get("name"): rule
        for group in payload["data"]["groups"]
        if group.get("name") == "taskflow-alertmanager.rules"
        for rule in group.get("rules", [])
    }
except (KeyError, TypeError, OSError, json.JSONDecodeError):
    sys.exit(1)
if not required.issubset(rules):
    sys.exit(1)
if any(rule.get("health") != "ok" or rule.get("lastError") for name, rule in rules.items() if name in required):
    sys.exit(1)
PY
    then
      return 0
    fi
    sleep 5
  done
  return 1
}

wait_for_prometheus_firing() {
  local timeout="$1" deadline query
  deadline=$((SECONDS + timeout))
  query='ALERTS{taskflow_lab="observabilidad-04",alertname=~"TaskFlowObs(Critical|Warning)"}'
  while (( SECONDS < deadline )); do
    if prom_query "$query" > "$WORK_DIR/prometheus-alerts.json" 2>/dev/null \
      && python3 - "$WORK_DIR/prometheus-alerts.json" <<'PY'
import json
import sys

required = {"TaskFlowObsCritical", "TaskFlowObsWarning"}
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    firing = {
        item["metric"].get("alertname")
        for item in payload["data"]["result"]
        if item["metric"].get("alertstate") == "firing"
        and item["metric"].get("taskflow_lab") == "observabilidad-04"
    }
except (KeyError, TypeError, OSError, json.JSONDecodeError):
    sys.exit(1)
if not required.issubset(firing):
    sys.exit(1)
PY
    then
      return 0
    fi
    sleep 5
  done
  return 1
}

wait_for_am_baseline() {
  local timeout="$1" deadline
  deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if am_get "$AM_ALERTS_PATH" > "$WORK_DIR/alertmanager-baseline.json" 2>/dev/null \
      && python3 - "$WORK_DIR/alertmanager-baseline.json" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        alerts = json.load(stream)
except (OSError, json.JSONDecodeError):
    sys.exit(1)
own = [a for a in alerts if a.get("labels", {}).get("taskflow_lab") == "observabilidad-04"]
critical = [a for a in own if a.get("labels", {}).get("alertname") == "TaskFlowObsCritical"]
warning = [a for a in own if a.get("labels", {}).get("alertname") == "TaskFlowObsWarning"]
for source in critical:
    source_status = source.get("status", {})
    if source_status.get("state") != "active":
        continue
    if source_status.get("silencedBy") or source_status.get("inhibitedBy"):
        continue
    fingerprint = source.get("fingerprint")
    for target in warning:
        target_status = target.get("status", {})
        if target_status.get("state") != "suppressed":
            continue
        if target_status.get("silencedBy"):
            continue
        if fingerprint and fingerprint in target_status.get("inhibitedBy", []):
            sys.exit(0)
sys.exit(1)
PY
    then
      return 0
    fi
    sleep 5
  done
  return 1
}

wait_for_silence_effects() {
  local id="$1" timeout="$2" deadline
  deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    if am_get "$AM_ALERTS_PATH" > "$WORK_DIR/alertmanager-silenced.json" 2>/dev/null \
      && python3 - "$WORK_DIR/alertmanager-silenced.json" "$id" <<'PY'
import json
import sys

silence_id = sys.argv[2]
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        alerts = json.load(stream)
except (OSError, json.JSONDecodeError):
    sys.exit(1)

# Un silencio creado por este lab nunca debe aparecer en otra alerta.
for alert in alerts:
    labels = alert.get("labels", {})
    if silence_id in alert.get("status", {}).get("silencedBy", []):
        if labels.get("alertname") != "TaskFlowObsCritical" or labels.get("taskflow_lab") != "observabilidad-04":
            sys.exit(1)

own = [a for a in alerts if a.get("labels", {}).get("taskflow_lab") == "observabilidad-04"]
critical = [a for a in own if a.get("labels", {}).get("alertname") == "TaskFlowObsCritical"]
warning = [a for a in own if a.get("labels", {}).get("alertname") == "TaskFlowObsWarning"]
for source in critical:
    source_status = source.get("status", {})
    if source_status.get("state") != "suppressed" or silence_id not in source_status.get("silencedBy", []):
        continue
    fingerprint = source.get("fingerprint")
    for target in warning:
        target_status = target.get("status", {})
        # La warning no está silenciada por este ID: sigue inhibida por la crítica.
        if silence_id in target_status.get("silencedBy", []):
            continue
        if target_status.get("state") != "suppressed":
            continue
        if fingerprint and fingerprint in target_status.get("inhibitedBy", []):
            sys.exit(0)
sys.exit(1)
PY
    then
      return 0
    fi
    sleep 5
  done
  return 1
}

verify_silence_object() {
  local id="$1" token="$2"
  am_get "/api/v2/silences" > "$WORK_DIR/silences.json"
  python3 - "$WORK_DIR/silences.json" "$id" "$token" <<'PY'
import json
import sys

silence_id, token = sys.argv[2:]
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        silences = json.load(stream)
    silence = next(item for item in silences if item.get("id") == silence_id)
except (OSError, StopIteration, json.JSONDecodeError):
    sys.exit(1)
if silence.get("createdBy") != "taskflow-observabilidad-04" or token not in silence.get("comment", ""):
    sys.exit(1)
matchers = {
    (item.get("name"), item.get("value"), item.get("isRegex", False), item.get("isEqual", True))
    for item in silence.get("matchers", [])
}
expected = {
    ("alertname", "TaskFlowObsCritical", False, True),
    ("taskflow_lab", "observabilidad-04", False, True),
}
if matchers != expected:
    sys.exit(1)
PY
}

step "Paso 1 — namespace y helper curl propio (sin port-forward)"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
start_helper
# Sólo se eliminan IDs guardados por ejecuciones anteriores de este mismo lab.
delete_recorded_silences

step "Paso 2 — reglas controladas y AlertmanagerConfig no-op"
kubectl apply -f prometheus-rule.yaml -f alertmanager-config.yaml
kubectl -n "$MON_NS" get prometheusrule/taskflow-alertmanager-rules \
  alertmanagerconfig/taskflow-alertmanager-routing

RULES_OK=0
if wait_for_rules 240; then
  RULES_OK=1
  ok "las reglas están cargadas y saludables en /api/v1/rules"
else
  die "Prometheus no cargó las reglas propias saludables"
fi

PROM_FIRING_OK=0
if wait_for_prometheus_firing 180; then
  PROM_FIRING_OK=1
  ok "TaskFlowObsCritical y TaskFlowObsWarning están firing en Prometheus"
else
  die "las alertas no llegaron a firing; revisá for:20s y /api/v1/rules"
fi

step "Paso 3 — comprobar inhibición antes de crear cualquier silencio"
AM_INHIBITION_OK=0
if wait_for_am_baseline 240; then
  AM_INHIBITION_OK=1
  ok "la crítica está active y la warning está suppressed con inhibitedBy de la crítica"
else
  die "no se comprobó la inhibición critical->warning; no se afirma éxito por una lista vacía"
fi

step "Paso 4 — crear una silencio acotada y con matchers exactos"
SILENCE_TOKEN="taskflow-observabilidad-04-$(date +%s)-$$"
SILENCE_BODY="$(python3 - "$SILENCE_TOKEN" <<'PY'
import datetime
import json
import sys

now = datetime.datetime.now(datetime.timezone.utc)
end = now + datetime.timedelta(minutes=15)
format_time = lambda value: value.strftime("%Y-%m-%dT%H:%M:%SZ")
print(json.dumps({
    "matchers": [
        {"name": "alertname", "value": "TaskFlowObsCritical", "isRegex": False, "isEqual": True},
        {"name": "taskflow_lab", "value": "observabilidad-04", "isRegex": False, "isEqual": True},
    ],
    "startsAt": format_time(now),
    "endsAt": format_time(end),
    "createdBy": "taskflow-observabilidad-04",
    "comment": "Silencio acotado sólo para la crítica del lab; " + sys.argv[1],
}))
PY
)"
printf '%s\n' "$SILENCE_BODY" > "$WORK_DIR/silence-request.json"
SILENCE_RESPONSE="$(am_curl_post "/api/v2/silences" "$SILENCE_BODY")"
if ! SILENCE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["silenceID"])' \
  <<<"$SILENCE_RESPONSE")"; then
  die "Alertmanager no devolvió un silenceID válido"
fi
valid_silence_id "$SILENCE_ID" || die "el silenceID recibido contiene caracteres no seguros"
printf '%s\n' "$SILENCE_ID" >> "$SILENCE_FILE"
printf '  Silencio creado con ID propio %s (vence a los 15 minutos).\n' "$SILENCE_ID"
SILENCE_OBJECT_OK=0
if verify_silence_object "$SILENCE_ID" "$SILENCE_TOKEN"; then
  SILENCE_OBJECT_OK=1
  ok "la API confirma comentario, createdBy y matchers exactos del silencio"
else
  die "el silencio creado no conservó los matchers/comentario propios"
fi

SILENCE_EFFECT_OK=0
if wait_for_silence_effects "$SILENCE_ID" 180; then
  SILENCE_EFFECT_OK=1
  ok "sólo la crítica tiene el nuevo silencedBy; la warning conserva inhibitedBy"
else
  die "no se pudo separar el efecto del silencio del efecto de la inhibición"
fi

echo "  grouping agrupa notificaciones; inhibition suprime la warning por la crítica."
echo "  silence es temporal y matcher-based; pending/firing son estados de Prometheus."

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
check_eq "las reglas controladas están cargadas" "$RULES_OK" "1"
check_eq "ambas alertas están firing en Prometheus" "$PROM_FIRING_OK" "1"
check_eq "critical inhibe warning con fingerprint verificable" "$AM_INHIBITION_OK" "1"
check_eq "el silencio tiene ID, comentario y matchers propios" "$SILENCE_OBJECT_OK" "1"
check_eq "el silencio afecta sólo a critical y no borra la inhibición" "$SILENCE_EFFECT_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
