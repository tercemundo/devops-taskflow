#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Observabilidad 04: Alertmanager
# Módulo: 04_observabilidad
#
# Borra SOLO los silenceID guardados por este lab, sus PrometheusRule y
# AlertmanagerConfig, el helper propio, taskflow-obs-alerts y su WORK_DIR.
# Nunca borra otras alertas/silencios ni el stack de monitoring.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-observabilidad-alertmanager"
EXPECTED_LAB="/tmp/lab-observabilidad-alertmanager"
NS="taskflow-obs-alerts"
EXPECTED_NS="taskflow-obs-alerts"
MON_NS="monitoring"
RULE="taskflow-alertmanager-rules"
CONFIG="taskflow-alertmanager-routing"
HELPER="taskflow-obs-alertmanager-curl"
AM_SVC="monitoring-kube-prometheus-alertmanager"
AM_URL="http://${AM_SVC}:9093"
AM_PROXY="/api/v1/namespaces/${MON_NS}/services/http:${AM_SVC}:9093/proxy"
SILENCE_FILE="$LAB/silence-ids"
SILENCE_IDS=()

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" \
  && "$MON_NS" == "monitoring" && "$RULE" == "taskflow-alertmanager-rules" \
  && "$CONFIG" == "taskflow-alertmanager-routing" \
  && "$HELPER" == "taskflow-obs-alertmanager-curl" \
  && "$AM_SVC" == "monitoring-kube-prometheus-alertmanager" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada." >&2
  exit 1
}
[[ ! -L "$SILENCE_FILE" ]] || die "el archivo de IDs es un symlink; no se lee ni se borra nada"

valid_silence_id() {
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]{7,}$ ]]
}

if [[ -f "$SILENCE_FILE" ]]; then
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    valid_silence_id "$id" || die "ID inválido en $SILENCE_FILE; no se toca ningún silencio"
    SILENCE_IDS+=("$id")
  done < "$SILENCE_FILE"
fi

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

# Sin API no se puede afirmar que un silencio fue borrado. Conservar los IDs es
# deliberado: permite reintentar sin perder la única referencia segura.
if (( ! CLUSTER_OK && ${#SILENCE_IDS[@]} > 0 )); then
  die "clúster no disponible y hay silencios propios pendientes; se conserva $LAB"
fi

if (( CLUSTER_OK && ${#SILENCE_IDS[@]} > 0 )); then
  command -v python3 >/dev/null 2>&1 \
    || die "python3 es necesario para confirmar silencios expirados; se conserva $LAB"
  kubectl -n "$MON_NS" get svc "$AM_SVC" >/dev/null 2>&1 \
    || die "Alertmanager no está disponible; se conservan los IDs en $SILENCE_FILE"
  [[ -f "$LAB/curl-helper.yaml" ]] \
    || die "falta el manifiesto del helper; se conservan los IDs y no se borra nada"
fi

am_get() {
  kubectl get --raw="${AM_PROXY}$1"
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

start_helper() {
  kubectl -n "$MON_NS" delete pod "$HELPER" \
    --ignore-not-found=true --wait=true --timeout=60s >/dev/null
  kubectl -n "$MON_NS" apply -f "$LAB/curl-helper.yaml" >/dev/null
  kubectl -n "$MON_NS" wait --for=condition=Ready "pod/$HELPER" --timeout=180s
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
        # DELETE expira el silencio; Alertmanager puede conservar el objeto
        # con status.state=expired en lugar de devolver 404 inmediatamente.
        if am_get "/api/v2/silence/${id}" > "$LAB/silence-${id}.json" 2>/dev/null \
          && python3 - "$LAB/silence-${id}.json" <<'PY'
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
  valid_silence_id "$id" || return 1
  if ! lookup="$(am_http_status GET "/api/v2/silence/${id}")"; then
    return 1
  fi
  case "$lookup" in
    404)
      return 0
      ;;
    200)
      if ! am_get "/api/v2/silence/${id}" > "$LAB/silence-${id}.json" 2>/dev/null \
        || ! assert_own_silence "$LAB/silence-${id}.json"; then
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
    *) echo "  HTTP $code al borrar el silencio propio $id" >&2; return 1 ;;
  esac
  wait_silence_gone "$id"
}

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  1) namespace $NS y todo su contenido:"
    kubectl get all -n "$NS" -o wide 2>/dev/null || true
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi
  echo "  2) PrometheusRule $MON_NS/$RULE y AlertmanagerConfig $MON_NS/$CONFIG"
  kubectl -n "$MON_NS" get prometheusrule "$RULE" alertmanagerconfig "$CONFIG" \
    2>/dev/null || true
  echo "  3) helper Pod $MON_NS/$HELPER"
  kubectl -n "$MON_NS" get pod "$HELPER" 2>/dev/null || true
else
  echo "  1) namespace $NS -> no se pudo verificar (kubectl/clúster no disponible)"
  echo "  2) regla/config/helper -> no se pudieron verificar"
fi
if (( ${#SILENCE_IDS[@]} > 0 )); then
  echo "  4) sólo estos silenceID creados por el lab:"
  printf '       %s\n' "${SILENCE_IDS[@]}"
else
  echo "  4) silencios propios -> no hay IDs registrados"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  5) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  5) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK && ${#SILENCE_IDS[@]} > 0 )); then
  echo "Iniciando helper propio para borrar únicamente los IDs registrados..."
  start_helper
  for id in "${SILENCE_IDS[@]}"; do
    echo "  Eliminando silenceID $id (esperando 404 o estado expired)..."
    delete_silence_by_id "$id" \
      || die "no se pudo confirmar el borrado de $id; se conserva $LAB para reintentar"
  done
fi

if (( CLUSTER_OK )); then
  if kubectl get namespace "$MON_NS" >/dev/null 2>&1 \
    && kubectl get crd prometheusrules.monitoring.coreos.com >/dev/null 2>&1; then
    echo "Eliminando sólo PrometheusRule $MON_NS/$RULE..."
    kubectl -n "$MON_NS" delete prometheusrule "$RULE" \
      --ignore-not-found=true --wait=true --timeout=90s
  fi
  if kubectl get namespace "$MON_NS" >/dev/null 2>&1 \
    && kubectl get crd alertmanagerconfigs.monitoring.coreos.com >/dev/null 2>&1; then
    echo "Eliminando sólo AlertmanagerConfig $MON_NS/$CONFIG..."
    kubectl -n "$MON_NS" delete alertmanagerconfig "$CONFIG" \
      --ignore-not-found=true --wait=true --timeout=90s
  fi
  if kubectl get namespace "$MON_NS" >/dev/null 2>&1; then
    echo "Eliminando helper propio $MON_NS/$HELPER..."
    kubectl -n "$MON_NS" delete pod "$HELPER" \
      --ignore-not-found=true --wait=true --timeout=90s
  fi
  echo "Eliminando namespace $NS y esperando su desaparición..."
  kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=180s
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "ERROR: el namespace $NS todavía existe" >&2
    exit 1
  fi
fi

if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza del ejercicio completada."
echo "NO se tocaron otras alertas, silencios, reglas, namespaces ni el stack."
