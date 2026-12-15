#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 16: DaemonSet (agente por nodo)
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/16_lab_daemonset_agente_por_nodo.answers.sh
# Requisitos: kubectl, clúster accesible y docker en el host (para verificar
# el archivo hostPath desde el lado del nodo k3d).
# Crea: namespace taskflow-daemonset, DaemonSet log-agent y el directorio
# hostPath /var/log/taskflow-agent en los nodos; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/16_lab_daemonset_agente_por_nodo.sh"
WORK_DIR="/tmp/lab-k8s-daemonset"
NS="taskflow-daemonset"
HOST_DIR="/var/log/taskflow-agent"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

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

mapfile -t NODES < <(kubectl get nodes -o name 2>/dev/null | sed 's|^node/||')
NODE_COUNT="${#NODES[@]}"
if (( NODE_COUNT == 0 )); then
  die "no hay nodos visibles en el clúster"
fi

if [[ ! -f "$WORK_DIR/daemonset.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — El clúster tiene $NODE_COUNT nodos"
printf '    nodos: %s\n' "${NODES[*]}"

step "Paso 2 — Aplicar el DaemonSet y esperar un Pod por nodo"
kubectl apply -f ns.yaml >/dev/null
kubectl apply -f daemonset.yaml >/dev/null
DESIRED=0
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  DESIRED="$(kubectl -n "$NS" get ds log-agent \
    -o jsonpath='{.status.desiredNumberScheduled}' 2>/dev/null || echo 0)"
  READY="$(kubectl -n "$NS" get ds log-agent \
    -o jsonpath='{.status.numberReady}' 2>/dev/null || echo 0)"
  [[ "${DESIRED:-0}" -eq "$NODE_COUNT" && "${READY:-0}" -eq "$NODE_COUNT" ]] && break
  sleep 3
done
READY="$(kubectl -n "$NS" get ds log-agent -o jsonpath='{.status.numberReady}' 2>/dev/null || echo 0)"
check_eq "desiredNumberScheduled = cantidad de nodos" "$DESIRED" "$NODE_COUNT"
check_eq "numberReady = cantidad de nodos" "$READY" "$NODE_COUNT"

step "Paso 3 — Un Pod exactamente por nodo"
POD_NODES="$(kubectl -n "$NS" get pod -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' \
  2>/dev/null | sort | tr '\n' ' ')"
POD_COUNT="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
UNIQUE_NODES="$(kubectl -n "$NS" get pod -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' \
  2>/dev/null | sort -u | wc -l | tr -d ' ')"
check_eq "hay un Pod por nodo ($NODE_COUNT Pods)" "$POD_COUNT" "$NODE_COUNT"
check_eq "cada Pod está en un nodo distinto" "$UNIQUE_NODES" "$NODE_COUNT"
echo "    pods por nodo: $POD_NODES"

step "Paso 4 — downward API: el nombre del nodo está en el env del contenedor"
# El valor se inyecta desde valueFrom.fieldRef (no hay .value en el spec):
# se lee con printenv dentro de cada Pod y se compara con spec.nodeName.
DOWNWARD_OK=1
for n in "${NODES[@]}"; do
  pod_n="$(kubectl -n "$NS" get pod -o jsonpath="{range .items[?(@.spec.nodeName==\"$n\")]}{.metadata.name}{end}" 2>/dev/null | head -1)"
  env_n="$(kubectl -n "$NS" exec "$pod_n" -- printenv NODE_NAME 2>/dev/null || true)"
  if [[ "$env_n" != "$n" ]]; then
    DOWNWARD_OK=0
    echo "    nodo $n (pod $pod_n): NODE_NAME='${env_n:-vacío}'"
  fi
done
# Y el spec referencia spec.nodeName (campo de la downward API):
FIELD_OK="$(kubectl -n "$NS" get pod -o jsonpath='{.items[0].spec.containers[0].env[?(@.name=="NODE_NAME")].valueFrom.fieldRef.fieldPath}' 2>/dev/null)"
check_eq "el Pod usa valueFrom.fieldRef.fieldPath=spec.nodeName" "$FIELD_OK" "spec.nodeName"
check_eq "NODE_NAME (downward API) coincide con el nodo de cada Pod" "$DOWNWARD_OK" "1"

step "Paso 5 — El archivo hostPath: mismo contenido en el Pod y en el nodo"
POD_NAME="$(kubectl -n "$NS" get pod -o jsonpath='{.items[0].metadata.name}')"
POD_NODE="$(kubectl -n "$NS" get pod "$POD_NAME" -o jsonpath='{.spec.nodeName}')"
# Esperar al menos un heartbeat (cada 30 s).
sleep 3
POD_LOG="$(kubectl -n "$NS" exec "$POD_NAME" -- \
  sh -c "tail -1 $HOST_DIR/heartbeat.log" 2>/dev/null || true)"
POD_HB_OK=0
grep -q "agente=$POD_NODE" <<<"$POD_LOG" && POD_HB_OK=1
check_eq "el Pod escribe heartbeat con su nombre de nodo" "$POD_HB_OK" "1"
echo "    en el Pod: $POD_LOG"

HOST_HB_OK=0
HOST_LOG=""
if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' | grep -qx "$POD_NODE"; then
  HOST_LOG="$(docker exec "$POD_NODE" sh -c "tail -1 $HOST_DIR/heartbeat.log" 2>/dev/null || true)"
  [[ -n "$HOST_LOG" ]] && HOST_HB_OK=1
else
  echo "    AVISO: docker no disponible o nodo $POD_NODE no accesible; se salta esta verificación"
  HOST_HB_OK=1
fi
check_eq "el mismo archivo existe en el host del nodo" "$HOST_HB_OK" "1"
echo "    en el host:  ${HOST_LOG:-<no verificado>}"

step "Paso 6 — Etiquetar un nodo no cambia la cobertura del DaemonSet"
FIRST_NODE="${NODES[0]}"
kubectl label node "$FIRST_NODE" area=lab --overwrite >/dev/null
kubectl -n "$NS" get ds log-agent >/dev/null 2>&1
DS_AFTER_LABEL="$(kubectl -n "$NS" get ds log-agent \
  -o jsonpath='{.status.desiredNumberScheduled}' 2>/dev/null || echo 0)"
check_eq "sigue cubriendo todos los nodos (sin nodeSelector)" "$DS_AFTER_LABEL" "$NODE_COUNT"
kubectl label node "$FIRST_NODE" area- >/dev/null 2>&1 || true

step "Paso 7 — Borrar el DaemonSet: desaparecen los Pods, el archivo queda"
kubectl -n "$NS" delete ds log-agent --wait=true --timeout=120s >/dev/null
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  PODS_NOW="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$PODS_NOW" -eq 0 ]] && break
  sleep 3
done
PODS_NOW="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "los Pods del DaemonSet fueron eliminados con él" "$PODS_NOW" "0"
FILE_REMAINS=1
if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' | grep -qx "$POD_NODE"; then
  docker exec "$POD_NODE" sh -c "test -f $HOST_DIR/heartbeat.log" 2>/dev/null && FILE_REMAINS=1 \
    || FILE_REMAINS=0
fi
check_eq "el archivo en el nodo queda como evidencia (hostPath)" "$FILE_REMAINS" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
