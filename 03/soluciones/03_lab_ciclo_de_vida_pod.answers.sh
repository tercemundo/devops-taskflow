#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 11: Ciclo de vida del Pod
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/11_lab_ciclo_de_vida_pod.answers.sh
# Requisitos: kubectl y un clúster accesible.
# Crea: namespace taskflow-lifecycle y 4 Pods de ejemplo; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/11_lab_ciclo_de_vida_pod.sh"
WORK_DIR="/tmp/lab-k8s-lifecycle"
NS="taskflow-lifecycle"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/pod-exito.yaml" || ! -f "$WORK_DIR/pod-crasheo.yaml" ]]; then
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
pod_restarts() { kubectl -n "$NS" get pod "$1" -o jsonpath='{.status.containerStatuses[0].restartCount}' 2>/dev/null || echo 0; }
pod_reason() { kubectl -n "$NS" get pod "$1" -o jsonpath='{.status.containerStatuses[0].state.waiting.reason}' 2>/dev/null || true; }
# Señal robusta de CrashLoopBackOff: el kubelet publica el back-off en Events.
crasheo_backoff() {
  if kubectl -n "$NS" describe pod pod-crasheo 2>/dev/null \
      | grep -q "Back-off restarting failed container"; then
    echo 1
  else
    echo 0
  fi
}

wait_until() { # $1 = función, $2 = argumento, $3 = valor esperado, $4 = timeout
  local fn="$1" arg="$2" want="$3" timeout="$4" got=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    got="$("$fn" "$arg" || true)"
    [[ "$got" == "$want" ]] && return 0
    sleep 3
  done
  return 1
}

step "Paso 1 — Namespace y los tres casos (éxito, fallo, crasheo)"
kubectl apply -f ns-pods.yaml >/dev/null
kubectl apply -f pod-exito.yaml >/dev/null
kubectl apply -f pod-fallo.yaml >/dev/null
kubectl apply -f pod-crasheo.yaml >/dev/null
echo "    los 3 Pods están siendo creados; mirá las fases con: kubectl -n $NS get pod -w"

step "Paso 2 — Fase final de cada caso"
wait_until pod_phase pod-exito Succeeded 90 || true
wait_until pod_phase pod-fallo Failed 90 || true
# CrashLoopBackOff aparece tras el primer reinicio (backoff de ~10 s).
wait_until crasheo_backoff "" 1 120 || true
check_eq "pod-exito terminó en Succeeded (restartPolicy: Never)" "$(pod_phase pod-exito)" "Succeeded"
check_eq "pod-fallo terminó en Failed (restartPolicy: Never)" "$(pod_phase pod-fallo)" "Failed"
check_eq "pod-crasheo entró en CrashLoopBackOff (restartPolicy: Always)" \
  "$(crasheo_backoff)" "1"

step "Paso 3 — Logs de cada caso"
EXITO_LOGS="$(kubectl -n "$NS" logs pod-exito 2>/dev/null || true)"
FALLO_LOGS="$(kubectl -n "$NS" logs pod-fallo 2>/dev/null || true)"
CRASHEO_LOGS="$(kubectl -n "$NS" logs pod-crasheo 2>/dev/null || true)"
EX_OK=0; grep -q "termine sin errores" <<<"$EXITO_LOGS" && EX_OK=1
FA_OK=0; grep -q "error simulado" <<<"$FALLO_LOGS" && FA_OK=1
CR_OK=0; [[ -n "$CRASHEO_LOGS" ]] && CR_OK=1
check_eq "logs de pod-exito muestran la salida final" "$EX_OK" "1"
check_eq "logs de pod-fallo muestran el error por stderr" "$FA_OK" "1"
check_eq "logs de pod-crasheo tienen contenido" "$CR_OK" "1"

step "Paso 4 — Reinicios y último estado"
# Esperar a que se acumulen 2 reinicios (el back-off de CrashLoopBackOff tarda).
RESTARTS=0
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  RESTARTS="$(pod_restarts pod-crasheo)"
  [[ "${RESTARTS:-0}" -ge 2 ]] && break
  sleep 3
done
LAST_STATE="$(kubectl -n "$NS" describe pod pod-crasheo | grep -A3 'Last State' | tr '\n' ' ')"
LS_OK=0; grep -q "Reason: *Error" <<<"$LAST_STATE" && LS_OK=1
check_eq "pod-crasheo acumula al menos 2 reinicios" \
  "$([[ "${RESTARTS:-0}" -ge 2 ]] && echo 1 || echo 0)" "1"
check_eq "Last State registra el motivo del reinicio (Error)" "$LS_OK" "1"

step "Paso 5 — Logs del intento anterior (--previous)"
PREV_LOGS="$(kubectl -n "$NS" logs pod-crasheo --previous 2>/dev/null || true)"
PREV_OK=0; [[ -n "$PREV_LOGS" ]] && PREV_OK=1
check_eq "logs --previous devuelve la salida del intento previo" "$PREV_OK" "1"

step "Paso 6 — Mismo error, otra política: restartPolicy Always sobre pod-fallo"
# restartPolicy es inmutable: se copia el manifiesto, se cambia y se recrea.
sed 's/name: pod-fallo$/name: pod-fallo-always/; s/restartPolicy: Never/restartPolicy: Always/' \
  pod-fallo.yaml > pod-fallo-always.yaml
kubectl -n "$NS" delete pod pod-fallo --wait=true --timeout=60s >/dev/null
kubectl apply -f pod-fallo-always.yaml >/dev/null
ALWAYS_RESTARTS=0
deadline=$((SECONDS + 90))
while (( SECONDS < deadline )); do
  ALWAYS_RESTARTS="$(pod_restarts pod-fallo-always 2>/dev/null || echo 0)"
  [[ "${ALWAYS_RESTARTS:-0}" -ge 1 ]] && break
  sleep 3
done
ALWAYS_PHASE="$(pod_phase pod-fallo-always)"
check_eq "con Always el mismo error se reintenta (reinicios >= 1)" \
  "$([[ "$ALWAYS_RESTARTS" -ge 1 ]] && echo 1 || echo 0)" "1"
check_eq "y la fase ya no es Failed (sigue Running/ContainerCreating)" \
  "$([[ "$ALWAYS_PHASE" != "Failed" && -n "$ALWAYS_PHASE" ]] && echo 1 || echo 0)" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
