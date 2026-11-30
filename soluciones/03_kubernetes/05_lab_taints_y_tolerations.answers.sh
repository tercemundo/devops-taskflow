#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 05: taints y tolerations
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/05_lab_taints_y_tolerations.answers.sh
# Requisitos: kubectl, clúster accesible y al menos 2 nodos sin la label de
#             node-role.kubernetes.io/control-plane.
# Crea: namespace taskflow-taints; marca un solo agent con la label del lab y
#       aplica/quita únicamente tf-lab/dedicated=special:NoSchedule. No drena nodos.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/05_lab_taints_y_tolerations.sh"
WORK_DIR="/tmp/lab-k8s-taints"
NS="taskflow-taints"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/deployments.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

active_pods() { # $1 = valor de la label app
  kubectl -n "$NS" get pods -l "app=$1" \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}'
}

WAIT_POD=""
wait_for_pod() { # $1 app, $2 fase, $3 nodo ("" = sin asignar), $4 timeout, $5 razón opcional
  local app="$1" expected_phase="$2" expected_node="$3" timeout="$4" expected_reason="${5:-}"
  local deadline=$((SECONDS + timeout))
  local pod="" phase="" node="" ready="" reason=""
  local -a pods=()
  WAIT_POD=""
  while (( SECONDS < deadline )); do
    mapfile -t pods < <(active_pods "$app")
    if (( ${#pods[@]} == 1 )); then
      pod="${pods[0]}"
      phase="$(kubectl -n "$NS" get pod "$pod" -o jsonpath='{.status.phase}')"
      node="$(kubectl -n "$NS" get pod "$pod" -o jsonpath='{.spec.nodeName}')"
      ready="$(kubectl -n "$NS" get pod "$pod" \
        -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"
      reason="$(kubectl -n "$NS" get pod "$pod" \
        -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].reason}')"
      if [[ "$phase" == "$expected_phase" && "$node" == "$expected_node" \
        && ( -z "$expected_reason" || "$reason" == "$expected_reason" ) ]]; then
        if [[ "$expected_phase" != "Running" || "$ready" == "True" ]]; then
          WAIT_POD="$pod"
          return 0
        fi
      fi
    fi
    sleep 2
  done
  printf '  Timeout para %s: fase=%s nodo=%s ready=%s razón=%s; se esperaba fase=%s nodo=%s razón=%s\n' \
    "$app" "$phase" "$node" "$ready" "$reason" "$expected_phase" "$expected_node" \
    "${expected_reason:-cualquiera}" >&2
  kubectl -n "$NS" get pods -l "app=$app" -o wide >&2 || true
  return 1
}

step "Paso 1 — exigir al menos 2 agents y elegir un único target"
mapfile -t AGENTS < <(kubectl get nodes \
  --selector='!node-role.kubernetes.io/control-plane' --sort-by=.metadata.name \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
(( ${#AGENTS[@]} >= 2 )) \
  || die "se requieren al menos 2 nodos sin node-role.kubernetes.io/control-plane; encontrados=${#AGENTS[@]}"
printf '  Agents elegibles: %s\n' "${AGENTS[*]}"

mapfile -t MARKED < <(kubectl get nodes --selector='tf-lab/taints-target=true' \
  --sort-by=.metadata.name -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
(( ${#MARKED[@]} <= 1 )) \
  || die "hay varios nodos con tf-lab/taints-target=true; ejecutá el cleanup del lab antes de continuar"

if (( ${#MARKED[@]} == 1 )); then
  TARGET="${MARKED[0]}"
  TARGET_IS_AGENT=0
  for agent in "${AGENTS[@]}"; do
    [[ "$agent" == "$TARGET" ]] && TARGET_IS_AGENT=1
  done
  (( TARGET_IS_AGENT == 1 )) || die "el nodo ya marcado ($TARGET) no es un agent elegible"
else
  TARGET="${AGENTS[0]}"
fi

TARGET_READY="$(kubectl get node "$TARGET" \
  -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"
TARGET_UNSCHEDULABLE="$(kubectl get node "$TARGET" -o jsonpath='{.spec.unschedulable}')"
[[ "$TARGET_READY" == "True" ]] || die "el nodo $TARGET no está Ready"
[[ "$TARGET_UNSCHEDULABLE" != "true" ]] || die "el nodo $TARGET está marcado como unschedulable"
printf '%s\n' "$TARGET" > target-node.txt

# Si una ejecución anterior quedó interrumpida, se restablece sólo el taint exacto
# del lab. Un valor ajeno con la misma key/effect no se pisa.
PREVIOUS_TAINT="$(kubectl get node "$TARGET" \
  -o go-template='{{range .spec.taints}}{{if and (eq .key "tf-lab/dedicated") (eq .effect "NoSchedule")}}{{.value}}{{end}}{{end}}')"
if [[ -n "$PREVIOUS_TAINT" && "$PREVIOUS_TAINT" != "special" ]]; then
  die "el nodo $TARGET ya tiene un tf-lab/dedicated:NoSchedule ajeno; no se sobrescribe"
elif [[ "$PREVIOUS_TAINT" == "special" ]]; then
  kubectl taint node "$TARGET" tf-lab/dedicated:NoSchedule-
fi

kubectl label node "$TARGET" tf-lab/taints-target=true --overwrite
echo "  Target: $TARGET"

step "Paso 2 — aplicar ambos Deployments antes del taint"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f deployments.yaml
kubectl -n "$NS" rollout status deployment/web-sin-toleracion --timeout=240s
kubectl -n "$NS" rollout status deployment/web-con-toleracion --timeout=240s
wait_for_pod web-sin-toleracion Running "$TARGET" 240 \
  || die "el Pod sin toleration no quedó Running y Ready en $TARGET"
SIN_BEFORE="$WAIT_POD"
wait_for_pod web-con-toleracion Running "$TARGET" 240 \
  || die "el Pod con toleration no quedó Running y Ready en $TARGET"
CON_BEFORE="$WAIT_POD"
SIN_UID_BEFORE="$(kubectl -n "$NS" get pod "$SIN_BEFORE" -o jsonpath='{.metadata.uid}')"
CON_UID_BEFORE="$(kubectl -n "$NS" get pod "$CON_BEFORE" -o jsonpath='{.metadata.uid}')"
INITIAL_BOTH_ON_TARGET=1
kubectl -n "$NS" get pods -o wide

step "Paso 3 — taint NoSchedule: los Pods activos no se expulsan"
kubectl taint node "$TARGET" tf-lab/dedicated=special:NoSchedule --overwrite
TAINT_VALUE="$(kubectl get node "$TARGET" \
  -o go-template='{{range .spec.taints}}{{if and (eq .key "tf-lab/dedicated") (eq .effect "NoSchedule")}}{{.value}}{{end}}{{end}}')"
[[ "$TAINT_VALUE" == "special" ]] || die "no se verificó el taint del lab"

NO_EVICTION_OK=1
SIN_UID_AFTER_TAINT="$(kubectl -n "$NS" get pod "$SIN_BEFORE" --ignore-not-found=true \
  -o jsonpath='{.metadata.uid}')"
CON_UID_AFTER_TAINT="$(kubectl -n "$NS" get pod "$CON_BEFORE" --ignore-not-found=true \
  -o jsonpath='{.metadata.uid}')"
SIN_PHASE_AFTER_TAINT="$(kubectl -n "$NS" get pod "$SIN_BEFORE" --ignore-not-found=true \
  -o jsonpath='{.status.phase}')"
CON_PHASE_AFTER_TAINT="$(kubectl -n "$NS" get pod "$CON_BEFORE" --ignore-not-found=true \
  -o jsonpath='{.status.phase}')"
[[ "$SIN_UID_AFTER_TAINT" == "$SIN_UID_BEFORE" \
  && "$SIN_PHASE_AFTER_TAINT" == "Running" ]] || NO_EVICTION_OK=0
[[ "$CON_UID_AFTER_TAINT" == "$CON_UID_BEFORE" \
  && "$CON_PHASE_AFTER_TAINT" == "Running" ]] || NO_EVICTION_OK=0
kubectl -n "$NS" get pods -o wide

step "Paso 4 — borrar los 2 Pods originales para forzar replanning"
kubectl -n "$NS" delete pod "$SIN_BEFORE" "$CON_BEFORE" \
  --ignore-not-found=true --wait=true --timeout=120s
wait_for_pod web-sin-toleracion Pending "" 120 Unschedulable \
  || die "el reemplazo sin toleration no quedó Pending/Unschedulable"
SIN_PENDING="$WAIT_POD"
wait_for_pod web-con-toleracion Running "$TARGET" 240 \
  || die "el reemplazo con toleration no quedó Running en el nodo tainted"
CON_REPLANNED="$WAIT_POD"
SIN_PENDING_UID="$(kubectl -n "$NS" get pod "$SIN_PENDING" -o jsonpath='{.metadata.uid}')"
CON_REPLANNED_UID="$(kubectl -n "$NS" get pod "$CON_REPLANNED" -o jsonpath='{.metadata.uid}')"
SIN_PENDING_NODE="$(kubectl -n "$NS" get pod "$SIN_PENDING" -o jsonpath='{.spec.nodeName}')"
CON_REPLANNED_NODE="$(kubectl -n "$NS" get pod "$CON_REPLANNED" -o jsonpath='{.spec.nodeName}')"
PENDING_REASON="$(kubectl -n "$NS" get pod "$SIN_PENDING" \
  -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].reason}')"
REPLANNING_OK=0
[[ "$SIN_PENDING_UID" != "$SIN_UID_BEFORE" \
  && "$CON_REPLANNED_UID" != "$CON_UID_BEFORE" ]] && REPLANNING_OK=1
kubectl -n "$NS" get pods -o wide
kubectl -n "$NS" describe pod "$SIN_PENDING" | sed -n '/Events/,$p' | tail -15

step "Paso 5 — quitar el taint y recrear sólo el Pod Pending"
kubectl taint node "$TARGET" tf-lab/dedicated:NoSchedule-
REMAINING_LAB_TAINT="$(kubectl get node "$TARGET" \
  -o go-template='{{range .spec.taints}}{{if and (eq .key "tf-lab/dedicated") (eq .effect "NoSchedule")}}{{.key}}{{end}}{{end}}')"
kubectl -n "$NS" delete pod "$SIN_PENDING" --wait=true --timeout=120s
wait_for_pod web-sin-toleracion Running "$TARGET" 240 \
  || die "tras quitar el taint, el Pod sin toleration no quedó Running"
SIN_FINAL="$WAIT_POD"
wait_for_pod web-con-toleracion Running "$TARGET" 60 \
  || die "el Pod con toleration no siguió Running al final"
CON_FINAL="$WAIT_POD"
FINAL_SIN_NODE="$(kubectl -n "$NS" get pod "$SIN_FINAL" -o jsonpath='{.spec.nodeName}')"
FINAL_CON_NODE="$(kubectl -n "$NS" get pod "$CON_FINAL" -o jsonpath='{.spec.nodeName}')"
TARGET_LABEL="$(kubectl get node "$TARGET" \
  -o go-template='{{index .metadata.labels "tf-lab/taints-target"}}')"
CON_TOLERATION="$(kubectl -n "$NS" get deploy web-con-toleracion \
  -o jsonpath='{.spec.template.spec.tolerations[?(@.key=="tf-lab/dedicated")].effect}')"
kubectl -n "$NS" get pods -o wide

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

check_eq "hay al menos 2 agents elegibles" "$(( ${#AGENTS[@]} >= 2 ? 1 : 0 ))" "1"
check_eq "inicialmente ambos Pods estaban Running en el target" "$INITIAL_BOTH_ON_TARGET" "1"
check_eq "NoSchedule no expulsó los Pods activos" "$NO_EVICTION_OK" "1"
check_eq "borrar los Pods produjo reemplazos nuevos" "$REPLANNING_OK" "1"
check_eq "el intolerante quedó Unschedulable" "$PENDING_REASON" "Unschedulable"
check_eq "el intolerante no tenía nodo asignado" "${SIN_PENDING_NODE:-sin-asignar}" "sin-asignar"
check_eq "el tolerante se replanificó en el nodo tainted" "$CON_REPLANNED_NODE" "$TARGET"
check_eq "la toleration del Deployment tiene effect NoSchedule" "$CON_TOLERATION" "NoSchedule"
check_eq "el taint del lab fue quitado" "${REMAINING_LAB_TAINT:-ausente}" "ausente"
check_eq "el intolerante final corre en el target" "$FINAL_SIN_NODE" "$TARGET"
check_eq "el tolerante final sigue en el target" "$FINAL_CON_NODE" "$TARGET"
check_eq "quitar el taint no recreó innecesariamente el tolerante" "$CON_FINAL" "$CON_REPLANNED"
check_eq "la label del lab queda disponible para el cleanup" "$TARGET_LABEL" "true"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
