#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 12: El viaje del Pod (events y logs)
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/12_lab_viaje_del_pod_events_y_logs.answers.sh
# Requisitos: kubectl y un clúster accesible (con acceso a un registry para
# nginx:1.27-alpine; si está cacheada el pull igual se registra con
# imagePullPolicy: Always).
# Crea: namespace taskflow-viaje y 2 Pods; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/12_lab_viaje_del_pod_events_y_logs.sh"
WORK_DIR="/tmp/lab-k8s-viaje"
NS="taskflow-viaje"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/ns-pod.yaml" || ! -f "$WORK_DIR/pod-imagen-rota.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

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

pod_phase() { kubectl -n "$NS" get pod "$1" -o jsonpath='{.status.phase}' 2>/dev/null || true; }
events_of() { kubectl -n "$NS" get events --field-selector "involvedObject.name=$1" \
  --sort-by=.lastTimestamp --no-headers 2>/dev/null || true; }
has_event() { # $1 = pod, $2 = reason
  events_of "$1" | awk '{print $3}' | grep -qx "$2" && echo 1 || echo 0
}
wait_phase() { # $1 = pod, $2 = fase, $3 = timeout
  local deadline=$((SECONDS + "$3"))
  while (( SECONDS < deadline )); do
    [[ "$(pod_phase "$1")" == "$2" ]] && return 0
    sleep 3
  done
  return 1
}

step "Paso 1 — El viaje de viaje-web (con imagePullPolicy: Always)"
kubectl apply -f ns-pod.yaml >/dev/null
wait_phase viaje-web Running 120 || true
check_eq "viaje-web llegó a Running" "$(pod_phase viaje-web)" "Running"

step "Paso 2 — Los eventos cuentan la historia completa"
SCHED_OK="$(has_event viaje-web Scheduled)"
PULLING_OK="$(has_event viaje-web Pulling)"
PULLED_OK="$(has_event viaje-web Pulled)"
STARTED_OK="$(has_event viaje-web Started)"
check_eq "evento Scheduled (el scheduler asignó el nodo)" "$SCHED_OK" "1"
check_eq "evento Pulling (el kubelet pidió la imagen)" "$PULLING_OK" "1"
check_eq "evento Pulled (la imagen llegó al nodo)" "$PULLED_OK" "1"
check_eq "evento Started (el contenedor arrancó)" "$STARTED_OK" "1"

step "Paso 3 — describe: spec y status en un solo lugar"
NODE_ASSIGNED="$(kubectl -n "$NS" get pod viaje-web -o jsonpath='{.spec.nodeName}')"
READY="$(kubectl -n "$NS" get pod viaje-web -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"
CONTAINER_ID="$(kubectl -n "$NS" get pod viaje-web \
  -o jsonpath='{.status.containerStatuses[0].containerID}')"
check_eq "el Pod tiene nodo asignado" "1" "$([[ -n "$NODE_ASSIGNED" ]] && echo 1 || echo 0)"
check_eq "la condición Ready es True" "$READY" "True"
check_eq "el contenedor tiene un containerID real" "1" "$([[ -n "$CONTAINER_ID" ]] && echo 1 || echo 0)"

step "Paso 4 — Troubleshooting: imagen inexistente"
kubectl apply -f pod-imagen-rota.yaml >/dev/null
ROTA_REASON=""
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  ROTA_REASON="$(kubectl -n "$NS" get pod pod-imagen-rota \
    -o jsonpath='{.status.containerStatuses[0].state.waiting.reason}' 2>/dev/null || true)"
  [[ "$ROTA_REASON" == "ImagePullBackOff" || "$ROTA_REASON" == "ErrImagePull" ]] && break
  sleep 3
done
ROTA_EVENTS="$(events_of pod-imagen-rota)"
EV_OK=0
grep -qE "ErrImagePull|ImagePullBackOff|FailedToPullImage" <<<"$ROTA_EVENTS" && EV_OK=1
check_eq "el Pod quedó esperando por la imagen (ErrImagePull/ImagePullBackOff)" \
  "$([[ "$ROTA_REASON" == "ImagePullBackOff" || "$ROTA_REASON" == "ErrImagePull" ]] && echo 1 || echo 0)" "1"
check_eq "los eventos registran el fallo de pull" "$EV_OK" "1"
echo "    motivo visto: ${ROTA_REASON:-desconocido}"

step "Paso 5 — Corregir el nombre de imagen con kubectl set image"
kubectl -n "$NS" set image pod/pod-imagen-rota web=nginx:1.27-alpine
wait_phase pod-imagen-rota Running 180 || true
check_eq "tras corregir la imagen el Pod quedó Running" "$(pod_phase pod-imagen-rota)" "Running"
FIXED_EVENTS="$(events_of pod-imagen-rota)"
FIX_OK=0
grep -q "Pulled" <<<"$FIXED_EVENTS" && FIX_OK=1
check_eq "los eventos muestran el pull exitoso posterior" "$FIX_OK" "1"

step "Paso 6 — Estado final"
POD_COUNT="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
RUNNING_COUNT="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null \
  | awk '$3=="Running"' | wc -l | tr -d ' ')"
check_eq "hay 2 Pods en el namespace" "$POD_COUNT" "2"
check_eq "los 2 quedaron Running" "$RUNNING_COUNT" "2"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
