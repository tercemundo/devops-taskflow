#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01: Qué es un Pod, nginx, inspección y mortalidad
# Módulo: 03_kubernetes
# Uso: bash 03/soluciones/01_lab_pod_basico_nginx.answers.sh
# Crea: namespace taskflow-pod-01 y 1 Pod; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/01_lab_pod_basico_nginx.sh"
WORK_DIR="/tmp/lab-k8s-pod-nginx"
NS="taskflow-pod-01"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/ns-pod.yaml" ]]; then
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

step "Paso 1 — Namespace y Pod nginx con un solo apply"
kubectl apply -f ns-pod.yaml
kubectl -n "$NS" wait --for=condition=Ready pod/nginx-pod --timeout=90s >/dev/null
NS_OK=0
kubectl get namespace "$NS" >/dev/null 2>&1 && NS_OK=1
POD_PHASE="$(kubectl -n "$NS" get pod nginx-pod -o jsonpath='{.status.phase}' 2>/dev/null || true)"
check_eq "el namespace taskflow-pod-01 existe" "$NS_OK" "1"
check_eq "nginx-pod quedó Running" "$POD_PHASE" "Running"

step "Paso 2 — Inspección del Pod (status, spec, logs)"
POD_NODE="$(kubectl -n "$NS" get pod nginx-pod -o jsonpath='{.spec.nodeName}')"
REQ_CPU="$(kubectl -n "$NS" get pod nginx-pod -o jsonpath='{.spec.containers[0].resources.requests.cpu}')"
DESCRIBE_OK=0
kubectl -n "$NS" describe pod nginx-pod | grep -q "Name: *nginx-pod" && DESCRIBE_OK=1
LOGS_OK=0
kubectl -n "$NS" logs nginx-pod 2>/dev/null | head -1 | grep -q "." && LOGS_OK=1
check_eq "el Pod tiene un nodo asignado (scheduled)" "1" "$([[ -n "$POD_NODE" ]] && echo 1 || echo 0)"
check_eq "el Pod declara requests.cpu=50m" "$REQ_CPU" "50m"
check_eq "describe muestra el Pod" "$DESCRIBE_OK" "1"
check_eq "logs del contenedor nginx accesibles" "$LOGS_OK" "1"

step "Paso 3 — Mortalidad: el Pod suelto NO se auto-repara"
kubectl -n "$NS" delete pod nginx-pod --wait=true --timeout=60s
sleep 3
POD_NAMES="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"
STILL_THERE=0
case " $POD_NAMES " in *"nginx-pod"*) STILL_THERE=1 ;; esac
REMAINING="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "nginx-pod NO fue recreado por nadie" "$STILL_THERE" "0"
check_eq "no quedan Pods en el namespace" "$REMAINING" "0"

step "Paso 4 — Contraste: un Deployment sí tendría controlador"
DRY_OUT="$(kubectl create deployment web --image=nginx:1.27-alpine -n "$NS" --dry-run=client -o yaml 2>/dev/null || true)"
DRY_OK=0
grep -q "kind: Deployment" <<<"$DRY_OUT" && DRY_OK=1
check_eq "el dry-run del Deployment genera un objeto válido (no se aplica)" "$DRY_OK" "1"
APPLIED_DEPLOY=0
kubectl -n "$NS" get deployment web >/dev/null 2>&1 && APPLIED_DEPLOY=1
check_eq "el Deployment NO se creó (fue sólo dry-run)" "$APPLIED_DEPLOY" "0"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"