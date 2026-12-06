#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 06: requests, limits, QoS y OOMKilled
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/06_lab_requests_limits_y_qos.answers.sh
# Requisitos: kubectl y un clúster accesible por el kubeconfig activo.
# Crea: namespace taskflow-limits y sus cuatro Pods; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/06_lab_requests_limits_y_qos.sh"
WORK_DIR="/tmp/lab-k8s-limits"
NS="taskflow-limits"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/qos-pods.yaml" || ! -f "$WORK_DIR/oom-demo.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

pod_field() { # $1 = Pod, $2 = expresión JSONPath sin llaves
  kubectl -n "$NS" get pod "$1" -o "jsonpath={$2}"
}

wait_for_oom() { # $1 = timeout en segundos
  local timeout="$1" status="" reason="" exit_code="" restarts="" phase=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    status="$(kubectl -n "$NS" get pod oom-demo \
      -o jsonpath='{.status.containerStatuses[0].state.terminated.reason}{"|"}{.status.containerStatuses[0].state.terminated.exitCode}{"|"}{.status.containerStatuses[0].restartCount}{"|"}{.status.phase}' \
      2>/dev/null || true)"
    IFS='|' read -r reason exit_code restarts phase <<<"$status"
    # El contenedor queda OOMKilled antes de que el kubelet propague el phase
    # Failed al Pod. Si se retorna sólo con el reason, la verificación del phase
    # lee un valor viejo (Running) y falla de forma intermitente.
    if [[ "$reason" == "OOMKilled" && "$exit_code" == "137" && "$phase" == "Failed" ]]; then
      return 0
    fi
    sleep 2
  done
  printf '  Timeout esperando OOMKilled/137 con phase Failed (estado=%s)\n' "${status:-sin datos}" >&2
  return 1
}

step "Paso 1 — namespace y Pods de las tres clases QoS"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f qos-pods.yaml
for pod in qos-guaranteed qos-burstable qos-besteffort; do
  kubectl -n "$NS" wait --for=condition=Ready "pod/$pod" --timeout=240s
done
kubectl -n "$NS" get pods qos-guaranteed qos-burstable qos-besteffort \
  -o custom-columns='NAME:.metadata.name,QOS:.status.qosClass,READY:.status.containerStatuses[0].ready'

step "Paso 2 — requests, limits y clases QoS exactas"
for pod in qos-guaranteed qos-burstable qos-besteffort; do
  echo "  $pod"
  kubectl -n "$NS" get pod "$pod" \
    -o jsonpath='  QoS={.status.qosClass}{"\n"}  requests: cpu={.spec.containers[0].resources.requests.cpu} memory={.spec.containers[0].resources.requests.memory}{"\n"}  limits:   cpu={.spec.containers[0].resources.limits.cpu} memory={.spec.containers[0].resources.limits.memory}{"\n"}'
done

GUARANTEED_QOS="$(pod_field qos-guaranteed .status.qosClass)"
BURSTABLE_QOS="$(pod_field qos-burstable .status.qosClass)"
BESTEFFORT_QOS="$(pod_field qos-besteffort .status.qosClass)"

G_REQ_CPU="$(pod_field qos-guaranteed .spec.containers[0].resources.requests.cpu)"
G_REQ_MEM="$(pod_field qos-guaranteed .spec.containers[0].resources.requests.memory)"
G_LIM_CPU="$(pod_field qos-guaranteed .spec.containers[0].resources.limits.cpu)"
G_LIM_MEM="$(pod_field qos-guaranteed .spec.containers[0].resources.limits.memory)"
B_REQ_CPU="$(pod_field qos-burstable .spec.containers[0].resources.requests.cpu)"
B_REQ_MEM="$(pod_field qos-burstable .spec.containers[0].resources.requests.memory)"
B_LIM_CPU="$(pod_field qos-burstable .spec.containers[0].resources.limits.cpu)"
B_LIM_MEM="$(pod_field qos-burstable .spec.containers[0].resources.limits.memory)"
E_REQ_CPU="$(pod_field qos-besteffort .spec.containers[0].resources.requests.cpu)"
E_REQ_MEM="$(pod_field qos-besteffort .spec.containers[0].resources.requests.memory)"
E_LIM_CPU="$(pod_field qos-besteffort .spec.containers[0].resources.limits.cpu)"
E_LIM_MEM="$(pod_field qos-besteffort .spec.containers[0].resources.limits.memory)"

step "Paso 3 — límite de memoria y terminación por OOM"
kubectl apply -f oom-demo.yaml
echo "  oom-demo reserva bloques de 4 MiB hasta superar su límite de 64 MiB."
wait_for_oom 300 || die "oom-demo no terminó con OOMKilled y exitCode 137"
kubectl -n "$NS" get pod oom-demo -o wide
kubectl -n "$NS" describe pod oom-demo | sed -n '/Last State\|Reason\|Exit Code\|Restart Count\|Events/,$p' | tail -35

OOM_REASON="$(pod_field oom-demo .status.containerStatuses[0].state.terminated.reason)"
OOM_EXIT_CODE="$(pod_field oom-demo .status.containerStatuses[0].state.terminated.exitCode)"
OOM_RESTARTS="$(pod_field oom-demo .status.containerStatuses[0].restartCount)"
OOM_PHASE="$(pod_field oom-demo .status.phase)"
OOM_RESTART_POLICY="$(pod_field oom-demo .spec.restartPolicy)"
OOM_MEMORY_LIMIT="$(pod_field oom-demo .spec.containers[0].resources.limits.memory)"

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
      "$description" "${expected:-<vacío>}" "${actual:-<vacío>}"
    fail=1
  fi
}

check_eq "qos-guaranteed tiene QoS Guaranteed" "$GUARANTEED_QOS" "Guaranteed"
check_eq "qos-burstable tiene QoS Burstable" "$BURSTABLE_QOS" "Burstable"
check_eq "qos-besteffort tiene QoS BestEffort" "$BESTEFFORT_QOS" "BestEffort"
check_eq "Guaranteed: requests.cpu = 100m" "$G_REQ_CPU" "100m"
check_eq "Guaranteed: requests.memory = 64Mi" "$G_REQ_MEM" "64Mi"
check_eq "Guaranteed: limits.cpu = requests.cpu" "$G_LIM_CPU" "$G_REQ_CPU"
check_eq "Guaranteed: limits.memory = requests.memory" "$G_LIM_MEM" "$G_REQ_MEM"
check_eq "Burstable: requests.cpu = 50m" "$B_REQ_CPU" "50m"
check_eq "Burstable: requests.memory = 32Mi" "$B_REQ_MEM" "32Mi"
check_eq "Burstable: limits.cpu = 100m" "$B_LIM_CPU" "100m"
check_eq "Burstable: limits.memory = 64Mi" "$B_LIM_MEM" "64Mi"
check_eq "BestEffort no define requests.cpu" "$E_REQ_CPU" ""
check_eq "BestEffort no define requests.memory" "$E_REQ_MEM" ""
check_eq "BestEffort no define limits.cpu" "$E_LIM_CPU" ""
check_eq "BestEffort no define limits.memory" "$E_LIM_MEM" ""
check_eq "oom-demo tiene límite de memoria de 64Mi" "$OOM_MEMORY_LIMIT" "64Mi"
check_eq "oom-demo terminó por OOMKilled" "$OOM_REASON" "OOMKilled"
check_eq "el contenedor OOM terminó con exitCode 137" "$OOM_EXIT_CODE" "137"
check_eq "restartPolicy Never evita reinicios" "$OOM_RESTART_POLICY" "Never"
check_eq "el contenedor OOM tiene restartCount 0" "$OOM_RESTARTS" "0"
check_eq "el Pod OOM quedó Failed, sin un bucle de reinicios" "$OOM_PHASE" "Failed"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
