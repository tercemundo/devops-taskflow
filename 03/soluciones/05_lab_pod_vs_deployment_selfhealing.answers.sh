#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 13: Pod suelto vs Deployment (self-healing)
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/13_lab_pod_vs_deployment_selfhealing.answers.sh
# Requisitos: kubectl y un clúster accesible.
# Crea: namespace taskflow-selfhealing, 1 Pod suelto y 1 Deployment (3 réplicas);
# no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/13_lab_pod_vs_deployment_selfhealing.sh"
WORK_DIR="/tmp/lab-k8s-selfhealing"
NS="taskflow-selfhealing"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/deployment.yaml" || ! -f "$WORK_DIR/pod-suelto.yaml" ]]; then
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

deploy_pods() { kubectl -n "$NS" get pod -l app=web-selfhealing --no-headers 2>/dev/null | awk '{print $1}'; }
deploy_running() { kubectl -n "$NS" get pod -l app=web-selfhealing --no-headers 2>/dev/null \
  | awk '$3=="Running"' | wc -l | tr -d ' '; }
wait_running() { # $1 = mínimo de Pods Running del Deployment, $2 = timeout
  local want="$1" timeout="$2"
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    (( $(deploy_running) >= want )) && return 0
    sleep 3
  done
  return 1
}

step "Paso 1 — Namespace, Pod suelto y Deployment (3 réplicas)"
kubectl apply -f ns.yaml >/dev/null
kubectl apply -f pod-suelto.yaml >/dev/null
kubectl apply -f deployment.yaml >/dev/null
kubectl -n "$NS" rollout status deployment/web-selfhealing --timeout=180s >/dev/null
# Si un run anterior escaló a más réplicas, el apply lleva el Deployment de
# vuelta a 3: esperar también a que los Pods extra terminen de salir.
kubectl -n "$NS" wait --for=condition=Ready pod/pod-suelto --timeout=90s >/dev/null 2>&1 || true
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  TOTAL_NOW="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$TOTAL_NOW" -le 4 ]] && break
  sleep 3
done
DEPLOY_READY="$(kubectl -n "$NS" get deployment web-selfhealing \
  -o jsonpath='{.status.readyReplicas}')"
SUETO_PHASE="$(kubectl -n "$NS" get pod pod-suelto -o jsonpath='{.status.phase}' 2>/dev/null || true)"
check_eq "el Deployment tiene 3 réplicas Ready" "$DEPLOY_READY" "3"
check_eq "el Pod suelto está Running" "$SUETO_PHASE" "Running"

step "Paso 2 — La jerarquía Deploy -> RS -> Pod"
RS_COUNT="$(kubectl -n "$NS" get rs -l app=web-selfhealing --no-headers 2>/dev/null | wc -l | tr -d ' ')"
RS_NAME="$(kubectl -n "$NS" get rs -l app=web-selfhealing -o name 2>/dev/null | head -1 | sed 's|^replicaset\.apps/||')"
RS_HASH_OK=0
[[ "$RS_NAME" == web-selfhealing-* ]] && RS_HASH_OK=1
TOTAL_PODS="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
echo "    ReplicaSet: $RS_NAME"
check_eq "el Deployment tiene un solo ReplicaSet (con el hash del template)" "$RS_COUNT" "1"
check_eq "el nombre del RS lleva el prefijo del Deployment" "$RS_HASH_OK" "1"
check_eq "hay 4 Pods en total (1 suelto + 3 del Deployment)" "$TOTAL_PODS" "4"

step "Paso 3 — Matar el Pod suelto: nadie lo reemplaza"
kubectl -n "$NS" delete pod pod-suelto --wait=true --timeout=60s >/dev/null
sleep 8
SUETO_BACK=0
kubectl -n "$NS" get pod pod-suelto >/dev/null 2>&1 && SUETO_BACK=1
AFTER_DELETE_COUNT="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "el Pod suelto NO fue recreado" "$SUETO_BACK" "0"
check_eq "quedan sólo los 3 Pods del Deployment" "$AFTER_DELETE_COUNT" "3"

step "Paso 4 — Matar un Pod del Deployment: el ReplicaSet lo reemplaza"
VICTIM="$(deploy_pods | head -1)"
kubectl -n "$NS" delete pod "$VICTIM" --wait=true --timeout=60s >/dev/null
# Espera a que desaparezca la víctima Y a que haya 3 Running de nuevo.
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  if ! grep -qx "$VICTIM" <<<"$(deploy_pods)" && (( $(deploy_running) >= 3 )); then
    break
  fi
  sleep 3
done
NEW_PODS="$(deploy_pods)"
VICTIM_STILL=0
grep -qx "$VICTIM" <<<"$NEW_PODS" && VICTIM_STILL=1
check_eq "la víctima fue eliminada" "$VICTIM_STILL" "0"
check_eq "el ReplicaSet repuso hasta 3 Pods Running" "$(deploy_running)" "3"
check_eq "siguen siendo 3 Pods en total (el suelto no volvió)" \
  "$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')" "3"
echo "    víctima: $VICTIM -> ahora: $(tr '\n' ' ' <<<"$NEW_PODS")"

step "Paso 5 — Escalar el Deployment a 5 réplicas"
kubectl -n "$NS" scale deployment/web-selfhealing --replicas=5 >/dev/null
kubectl -n "$NS" rollout status deployment/web-selfhealing --timeout=180s >/dev/null
READY5="$(kubectl -n "$NS" get deployment web-selfhealing -o jsonpath='{.status.readyReplicas}')"
PODS5="$(kubectl -n "$NS" get pod -l app=web-selfhealing --no-headers 2>/dev/null | wc -l | tr -d ' ')"
RS_COUNT5="$(kubectl -n "$NS" get rs -l app=web-selfhealing --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "el Deployment reporta 5 réplicas Ready" "$READY5" "5"
check_eq "hay 5 Pods del Deployment" "$PODS5" "5"
check_eq "sigue siendo UN solo ReplicaSet (escala el mismo)" "$RS_COUNT5" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
