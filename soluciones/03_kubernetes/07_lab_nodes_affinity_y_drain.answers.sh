#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 07: nodes, afinidad y drain selectivo
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/07_lab_nodes_affinity_y_drain.answers.sh
# Requisitos: kubectl, dos agents Ready/schedulable y permisos para nodos.
# Crea: namespace taskflow-nodes, dos Deployments y labels tf-lab/* en A/B.
# No expulsa cargas ajenas: el drain usa --pod-selector=lab=taskflow-nodes.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/07_lab_nodes_affinity_y_drain.sh"
WORK_DIR="/tmp/lab-k8s-nodes"
NS="taskflow-nodes"
NODE_A_FILE="$WORK_DIR/node-a"
NODE_B_FILE="$WORK_DIR/node-b"
CORDON_FILE="$WORK_DIR/cordoned-by-lab"
NODE_A_DRAINING=""

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/web-pin.yaml" || ! -f "$WORK_DIR/web-spread.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

label_value() { # $1 = nodo, $2 = clave de label
  local node="$1" key="$2"
  kubectl get node "$node" \
    -o go-template="{{with index .metadata.labels \"$key\"}}{{.}}{{end}}"
}

# Lista única de Pods no Terminating. Pending conserva NODE vacío y los UID
# permiten demostrar que los reemplazos son objetos nuevos.
pods_tsv() { # $1 = selector de labels
  local selector="$1"
  kubectl -n "$NS" get pods -l "$selector" \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\t"}}{{with .spec.nodeName}}{{.}}{{end}}{{"\t"}}{{.metadata.uid}}{{"\t"}}{{.status.phase}}{{"\t"}}{{range .status.conditions}}{{if eq .type "Ready"}}{{.status}}{{end}}{{end}}{{"\n"}}{{end}}{{end}}'
}

distribution_counts() { # $1 = selector; salida: en_A|en_B|total_activos
  local selector="$1" rows
  rows="$(pods_tsv "$selector")"
  awk -F '\t' -v node_a="$NODE_A" -v node_b="$NODE_B" '
    NF {
      total++
      if ($2 == node_a) in_a++
      if ($2 == node_b) in_b++
    }
    END {printf "%d|%d|%d\n", in_a + 0, in_b + 0, total + 0}
  ' <<<"$rows"
}

wait_ready_count() { # $1 = selector, $2 = total esperado, $3 = timeout
  local selector="$1" expected="$2" timeout="$3" rows="" total=0 ready=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    rows="$(pods_tsv "$selector")"
    read -r total ready <<<"$(awk -F '\t' \
      'NF {total++; if ($5 == "True") ready++} END {print total + 0, ready + 0}' <<<"$rows")"
    if (( total == expected && ready == expected )); then
      return 0
    fi
    sleep 2
  done
  printf '  Timeout con %s: activos=%s Ready=%s; esperados=%s\n' \
    "$selector" "$total" "$ready" "$expected" >&2
  return 1
}

wait_distribution() { # selector, esperado_A, esperado_B, total, timeout
  local selector="$1" expected_a="$2" expected_b="$3" expected_total="$4"
  local timeout="$5" counts="" a=0 b=0 total=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    counts="$(distribution_counts "$selector")"
    IFS='|' read -r a b total <<<"$counts"
    if (( a == expected_a && b == expected_b && total == expected_total )); then
      return 0
    fi
    sleep 2
  done
  printf '  Timeout con %s: A=%s B=%s total=%s; esperado A=%s B=%s total=%s\n' \
    "$selector" "$a" "$b" "$total" "$expected_a" "$expected_b" "$expected_total" >&2
  return 1
}

wait_zero_lab_on_node() { # $1 = nodo, $2 = timeout
  local node="$1" timeout="$2" rows="" current=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    rows="$(pods_tsv 'lab=taskflow-nodes')"
    current="$(awk -F '\t' -v node="$node" \
      '$2 == node {n++} END {print n + 0}' <<<"$rows")"
    (( current == 0 )) && return 0
    sleep 2
  done
  printf '  Timeout: quedan %s Pods activos del lab en %s\n' "$current" "$node" >&2
  return 1
}

restore_after_interrupt() {
  local status=$?
  if [[ -n "${NODE_A_DRAINING:-}" && -f "$CORDON_FILE" ]]; then
    echo "  Restaurando $NODE_A_DRAINING tras la interrupción..." >&2
    if kubectl uncordon "$NODE_A_DRAINING"; then
      rm -f -- "$CORDON_FILE"
    else
      echo "  No se pudo hacer uncordon; el cleanup conservará el nodo en $CORDON_FILE" >&2
    fi
  fi
  return "$status"
}

step "Paso 1 — preflight de agents, sin modificar el clúster"
# Todo nodo que no sea control-plane/master se considera agent/worker. Esto
# incluye instalaciones donde kubectl muestra ROLES=<none> para los agents.
mapfile -t ALL_AGENTS < <(kubectl get nodes \
  -l '!node-role.kubernetes.io/control-plane,!node-role.kubernetes.io/master' \
  --sort-by=.metadata.name \
  -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}')
(( ${#ALL_AGENTS[@]} >= 2 )) || die "se requieren al menos dos agents; encontrados=${#ALL_AGENTS[@]}"

# Un cordon previo puede ser mantenimiento de otra persona: se aborta antes de
# crear recursos o labels, en lugar de apropiarse del nodo o hacer uncordon.
CORDONED=()
for node in "${ALL_AGENTS[@]}"; do
  unschedulable="$(kubectl get node "$node" -o jsonpath='{.spec.unschedulable}')"
  [[ "$unschedulable" == "true" ]] && CORDONED+=("$node")
done
(( ${#CORDONED[@]} == 0 )) \
  || die "agents cordoned por un motivo no perteneciente a esta ejecución: ${CORDONED[*]}"

HEALTHY_AGENTS=()
for node in "${ALL_AGENTS[@]}"; do
  ready="$(kubectl get node "$node" \
    -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"
  blocking_taints="$(kubectl get node "$node" \
    -o go-template='{{range .spec.taints}}{{if or (eq .effect "NoSchedule") (eq .effect "NoExecute")}}{{.key}}{{"\n"}}{{end}}{{end}}')"
  if [[ "$ready" == "True" && -z "${blocking_taints//[[:space:]]/}" ]]; then
    HEALTHY_AGENTS+=("$node")
  else
    echo "  Se excluye $node (Ready=$ready; taints=${blocking_taints//$'\n'/,})"
  fi
done
(( ${#HEALTHY_AGENTS[@]} >= 2 )) \
  || die "no hay dos agents Ready, schedulable y sin taints NoSchedule/NoExecute"

NODE_A="${HEALTHY_AGENTS[0]}"
NODE_B="${HEALTHY_AGENTS[1]}"
[[ "$NODE_A" != "$NODE_B" ]] || die "NODE_A y NODE_B deben ser distintos"
HOST_A="$(label_value "$NODE_A" 'kubernetes.io/hostname')"
HOST_B="$(label_value "$NODE_B" 'kubernetes.io/hostname')"
[[ -n "$HOST_A" && -n "$HOST_B" && "$HOST_A" != "$HOST_B" ]] \
  || die "los agents necesitan valores distintos de kubernetes.io/hostname"

# Labels de una ejecución anterior en otros nodos ampliarían los dominios del
# scheduler. No se borran automáticamente: se pide una limpieza explícita.
FOREIGN_LAB_LABELS=0
while IFS= read -r node; do
  [[ -z "$node" ]] && continue
  if [[ "$node" != "$NODE_A" && "$node" != "$NODE_B" ]]; then
    echo "  Label tf-lab previa fuera de A/B: $node" >&2
    FOREIGN_LAB_LABELS=1
  fi
done < <(
  kubectl get nodes -l 'tf-lab/worker' --sort-by=.metadata.name \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}'
  kubectl get nodes -l 'tf-lab/pin' --sort-by=.metadata.name \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}'
)
(( FOREIGN_LAB_LABELS == 0 )) \
  || die "hay labels tf-lab en otros nodos; ejecutá el cleanup antes de continuar"

printf '%s\n' "$NODE_A" > "$NODE_A_FILE"
printf '%s\n' "$NODE_B" > "$NODE_B_FILE"
# Si quedó un marcador pero todos los agents están schedulable, es obsoleto.
rm -f -- "$CORDON_FILE"
echo "  NODE_A=$NODE_A (hostname=$HOST_A)"
echo "  NODE_B=$NODE_B (hostname=$HOST_B)"

step "Paso 2 — labels exclusivas del lab, namespace y Deployments"
kubectl label node "$NODE_A" tf-lab/worker=true --overwrite
kubectl label node "$NODE_B" tf-lab/worker=true --overwrite
kubectl label node "$NODE_A" tf-lab/pin=target --overwrite
# Hace repetible la respuesta después de una ejecución que movió el pin a B.
if [[ -n "$(label_value "$NODE_B" 'tf-lab/pin')" ]]; then
  kubectl label node "$NODE_B" tf-lab/pin-
fi

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f web-pin.yaml
kubectl apply -f web-spread.yaml
# Un rollout nuevo obliga a reprogramar Pods de una ejecución anterior que
# podrían seguir en B aunque el pin haya vuelto a A.
kubectl -n "$NS" rollout restart deployment/web-pin
kubectl -n "$NS" rollout restart deployment/web-spread
kubectl -n "$NS" rollout status deployment/web-pin --timeout=300s
kubectl -n "$NS" rollout status deployment/web-spread --timeout=300s

wait_distribution 'app=web-pin' 2 0 2 180 \
  || die "web-pin no quedó con dos Pods activos únicamente en NODE_A"
wait_distribution 'app=web-spread' 2 2 4 180 \
  || die "web-spread no quedó distribuido 2/2 entre NODE_A y NODE_B"
IFS='|' read -r PIN_A_BEFORE PIN_B_BEFORE PIN_TOTAL_BEFORE \
  <<<"$(distribution_counts 'app=web-pin')"
IFS='|' read -r SPREAD_A_BEFORE SPREAD_B_BEFORE SPREAD_TOTAL_BEFORE \
  <<<"$(distribution_counts 'app=web-spread')"

printf '  Pods activos iniciales (no se cuentan los Terminating):\n'
printf '  %-42s %-28s %-38s %s\n' NAME NODE UID PHASE
while IFS=$'\t' read -r name node uid phase ready; do
  [[ -n "$name" ]] && printf '  %-42s %-28s %-38s %s\n' "$name" "${node:-<pending>}" "$uid" "$phase"
done < <(pods_tsv 'lab=taskflow-nodes')

mapfile -t PIN_UIDS_BEFORE < <(pods_tsv 'app=web-pin' \
  | awk -F '\t' -v node="$NODE_A" '$2 == node {print $3}' | sort -u)

PIN_SELECTOR="$(kubectl -n "$NS" get deployment web-pin \
  -o go-template='{{index .spec.template.spec.nodeSelector "tf-lab/pin"}}')"
SPREAD_SELECTOR="$(kubectl -n "$NS" get deployment web-spread \
  -o go-template='{{index .spec.template.spec.nodeSelector "tf-lab/worker"}}')"
SPREAD_SKEW="$(kubectl -n "$NS" get deployment web-spread \
  -o jsonpath='{.spec.template.spec.topologySpreadConstraints[0].maxSkew}')"
SPREAD_KEY="$(kubectl -n "$NS" get deployment web-spread \
  -o jsonpath='{.spec.template.spec.topologySpreadConstraints[0].topologyKey}')"
SPREAD_POLICY="$(kubectl -n "$NS" get deployment web-spread \
  -o jsonpath='{.spec.template.spec.topologySpreadConstraints[0].whenUnsatisfiable}')"
SPREAD_MATCH_KEY="$(kubectl -n "$NS" get deployment web-spread \
  -o jsonpath='{.spec.template.spec.topologySpreadConstraints[0].matchLabelKeys[0]}')"

step "Paso 3 — mover el pin de A a B y drenar sólo Pods del lab"
# nodeSelector no desaloja Pods que ya corren: el pin existente permanece en A
# hasta que el drain lo desaloja. Los reemplazos ya sólo podrán usar B.
kubectl label node "$NODE_A" tf-lab/pin-
kubectl label node "$NODE_B" tf-lab/pin=target --overwrite

printf '%s\n' "$NODE_A" > "$CORDON_FILE"
NODE_A_DRAINING="$NODE_A"
trap restore_after_interrupt EXIT
kubectl drain "$NODE_A" \
  --pod-selector='lab=taskflow-nodes' \
  --ignore-daemonsets \
  --delete-emptydir-data \
  --force \
  --grace-period=5 \
  --timeout=120s

step "Paso 4 — verificar recreación en B antes de uncordon A"
kubectl -n "$NS" rollout status deployment/web-pin --timeout=240s
wait_distribution 'app=web-pin' 0 2 2 180 \
  || die "web-pin no quedó con dos Pods activos únicamente en NODE_B"
wait_ready_count 'app=web-pin' 2 180 \
  || die "los dos reemplazos de web-pin en NODE_B no llegaron a Ready"
wait_zero_lab_on_node "$NODE_A" 120 \
  || die "todavía hay Pods activos del lab en NODE_A"
IFS='|' read -r PIN_A_AFTER PIN_B_AFTER PIN_TOTAL_AFTER \
  <<<"$(distribution_counts 'app=web-pin')"
ACTIVE_LAB_A_AFTER="$(pods_tsv 'lab=taskflow-nodes' \
  | awk -F '\t' -v node="$NODE_A" '$2 == node {n++} END {print n + 0}')"
mapfile -t PIN_UIDS_AFTER < <(pods_tsv 'app=web-pin' \
  | awk -F '\t' -v node="$NODE_B" '$2 == node {print $3}' | sort -u)

printf '  Pods activos después del drain (Pending puede tener NODE vacío):\n'
printf '  %-42s %-28s %-38s %s\n' NAME NODE UID PHASE
while IFS=$'\t' read -r name node uid phase ready; do
  [[ -n "$name" ]] && printf '  %-42s %-28s %-38s %s\n' "$name" "${node:-<pending>}" "$uid" "$phase"
done < <(pods_tsv 'lab=taskflow-nodes')
echo "  UID web-pin antes: ${PIN_UIDS_BEFORE[*]:-ninguno}"
echo "  UID web-pin ahora: ${PIN_UIDS_AFTER[*]:-ninguno}"
echo "  Nota: web-spread puede dejar reemplazos Pending mientras A está cordoned;"
echo "  DoNotSchedule impide violar maxSkew=1. Uncordon no reubica Pods ya Running."

step "Paso 5 — devolver A a schedulable"
kubectl uncordon "$NODE_A"
rm -f -- "$CORDON_FILE"
NODE_A_DRAINING=""
trap - EXIT
A_UNSCHEDULABLE="$(kubectl get node "$NODE_A" -o jsonpath='{.spec.unschedulable}')"
A_UNSCHEDULABLE="${A_UNSCHEDULABLE:-false}"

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

PIN_RECREATED_OK=1
if (( ${#PIN_UIDS_BEFORE[@]} != 2 || ${#PIN_UIDS_AFTER[@]} != 2 )); then
  PIN_RECREATED_OK=0
fi
for old_uid in "${PIN_UIDS_BEFORE[@]}"; do
  if printf '%s\n' "${PIN_UIDS_AFTER[@]}" | grep -Fxq "$old_uid"; then
    PIN_RECREATED_OK=0
  fi
done

check_eq "web-pin usa tf-lab/pin=target" "$PIN_SELECTOR" "target"
check_eq "web-spread usa tf-lab/worker=true" "$SPREAD_SELECTOR" "true"
check_eq "topology spread usa maxSkew=1" "$SPREAD_SKEW" "1"
check_eq "topology spread usa kubernetes.io/hostname" "$SPREAD_KEY" "kubernetes.io/hostname"
check_eq "topology spread usa DoNotSchedule" "$SPREAD_POLICY" "DoNotSchedule"
check_eq "cada ReplicaSet distribuye su propia revisión" "$SPREAD_MATCH_KEY" "pod-template-hash"
check_eq "inicialmente web-pin tuvo 2 Pods sólo en A" \
  "$PIN_A_BEFORE/$PIN_B_BEFORE/$PIN_TOTAL_BEFORE" "2/0/2"
check_eq "inicialmente web-spread quedó 2/2 entre A/B" \
  "$SPREAD_A_BEFORE/$SPREAD_B_BEFORE/$SPREAD_TOTAL_BEFORE" "2/2/4"
check_eq "después del drain web-pin quedó 0/2 entre A/B" \
  "$PIN_A_AFTER/$PIN_B_AFTER/$PIN_TOTAL_AFTER" "0/2/2"
check_eq "no quedaron Pods activos del lab en A antes del uncordon" \
  "$ACTIVE_LAB_A_AFTER" "0"
check_eq "los dos Pods pin son reemplazos con UID distinto" "$PIN_RECREATED_OK" "1"
check_eq "NODE_A volvió a ser schedulable" "$A_UNSCHEDULABLE" "false"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
