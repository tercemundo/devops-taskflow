#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 10: Pods básicos, namespace y mortalidad
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/10_lab_pods_basicos.answers.sh
# Requisitos: kubectl y un clúster accesible.
# Crea: namespace taskflow-pods y 2 Pods; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/10_lab_pods_basicos.sh"
WORK_DIR="/tmp/lab-k8s-pods"
NS="taskflow-pods"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/ns-pod.yaml" || ! -f "$WORK_DIR/pod-secundario.yaml" ]]; then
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

step "Paso 1 — Namespace y Pod suelto con un solo apply"
kubectl apply -f ns-pod.yaml
kubectl -n "$NS" wait --for=condition=Ready pod/primer-pod --timeout=90s >/dev/null
NS_OK=0
kubectl get namespace "$NS" >/dev/null 2>&1 && NS_OK=1
POD_PHASE="$(kubectl -n "$NS" get pod primer-pod \
  -o jsonpath='{.status.phase}' 2>/dev/null || true)"
check_eq "el namespace taskflow-pods existe" "$NS_OK" "1"
check_eq "primer-pod quedó Running" "$POD_PHASE" "Running"

step "Paso 2 — Aislamiento del namespace"
# Sin -n: el namespace por defecto no ve los Pods del lab.
DEFAULT_NS_PODS="$(kubectl get pods --no-headers 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"
ALL_NS_PODS="$(kubectl get pods -A --no-headers 2>/dev/null | awk '{print $2}' | tr '\n' ' ')"
ISOLATION_OK=0
case " $DEFAULT_NS_PODS " in *"primer-pod"*) ;; *) ISOLATION_OK=1 ;; esac
case " $ALL_NS_PODS " in *"primer-pod"*) ISOLATION_OK=$((ISOLATION_OK + 1)) ;; esac
check_eq "primer-pod NO se ve sin -n y SÍ se ve con -A" "$ISOLATION_OK" "2"

step "Paso 3 — Inspección del Pod (status y spec)"
POD_NODE="$(kubectl -n "$NS" get pod primer-pod -o jsonpath='{.spec.nodeName}')"
REQ_CPU="$(kubectl -n "$NS" get pod primer-pod \
  -o jsonpath='{.spec.containers[0].resources.requests.cpu}')"
DESCRIBE_OK=0
kubectl -n "$NS" describe pod primer-pod | grep -q "Name: *primer-pod" && DESCRIBE_OK=1
check_eq "el Pod tiene un nodo asignado (scheduled)" "1" "$([[ -n "$POD_NODE" ]] && echo 1 || echo 0)"
check_eq "el Pod declara requests.cpu=50m" "$REQ_CPU" "50m"
check_eq "describe muestra el Pod" "$DESCRIBE_OK" "1"

step "Paso 4 — Segundo Pod (pod-diagnostico)"
kubectl apply -f pod-secundario.yaml
kubectl -n "$NS" wait --for=condition=Ready pod/pod-diagnostico --timeout=90s >/dev/null
POD_COUNT="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
DIAG_PHASE="$(kubectl -n "$NS" get pod pod-diagnostico \
  -o jsonpath='{.status.phase}' 2>/dev/null || true)"
check_eq "hay 2 Pods en el namespace" "$POD_COUNT" "2"
check_eq "pod-diagnostico quedó Running" "$DIAG_PHASE" "Running"

step "Paso 5 — Mortalidad: el Pod suelto NO se auto-repara"
kubectl -n "$NS" delete pod primer-pod --wait=true --timeout=60s
# Tolerancia: le damos unos segundos por si el kubelet tarda en reflejar el borrado.
sleep 5
POD_NAMES="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"
STILL_THERE=0
case " $POD_NAMES " in *"primer-pod"*) STILL_THERE=1 ;; esac
REMAINING="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "primer-pod NO fue recreado por nadie" "$STILL_THERE" "0"
check_eq "solo sobrevive pod-diagnostico" "$REMAINING" "1"

step "Paso 6 — Contraste: un Deployment sí tendría controlador"
DRY_OUT="$(kubectl create deployment web --image=nginx:1.27-alpine \
  -n "$NS" --dry-run=client -o yaml 2>/dev/null || true)"
DRY_OK=0
grep -q "kind: Deployment" <<<"$DRY_OUT" && DRY_OK=1
check_eq "el dry-run del Deployment genera un objeto válido (pero no se aplica)" "$DRY_OK" "1"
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
