#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 01: Pods, Deployments, rollout y canary
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/01_lab_pods_deployments_estrategias.answers.sh
# Requisitos: kubectl y un clúster accesible por el kubeconfig activo.
# Crea: namespace taskflow-lab y todos sus recursos; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/01_lab_pods_deployments_estrategias.sh"
WORK_DIR="/tmp/lab-k8s-workloads"
NS="taskflow-lab"
BROKEN_IMAGE="nginx:1.99-no-existe"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/deployment-v1.yaml" || ! -f "$WORK_DIR/deployment-canary.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

ready_endpoints() {
  local ips
  ips="$(kubectl -n "$NS" get endpoints taskflow-web-svc \
    -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
  if [[ -z "${ips//[[:space:]]/}" ]]; then
    printf '0\n'
  else
    wc -w <<<"$ips"
  fi
}

wait_for_endpoints() { # $1 = cantidad esperada, $2 = timeout en segundos
  local expected="$1" timeout="$2" current=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(ready_endpoints)"
    (( current == expected )) && return 0
    sleep 3
  done
  printf '  Timeout: endpoints ready=%s, esperados=%s\n' "$current" "$expected" >&2
  return 1
}

step "Paso 1 — namespace y Deployment v1"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f deployment-v1.yaml
kubectl -n "$NS" rollout status deployment/taskflow-web --timeout=240s
kubectl -n "$NS" get deploy,rs,pods -l app=taskflow-web -o wide

step "Paso 2 — inspección del Pod y de la estrategia"
POD="$(kubectl -n "$NS" get pods -l app=taskflow-web,version=v1 \
  --sort-by=.metadata.name -o jsonpath='{.items[0].metadata.name}')"
[[ -n "$POD" ]] || die "no se encontró un Pod v1"
echo "  Pod seleccionado: $POD"
kubectl -n "$NS" describe pod "$POD" | sed -n '/Events/,$p'
kubectl -n "$NS" get deploy taskflow-web -o jsonpath='{.spec.strategy}'; echo

step "Paso 3 — Rolling Update a nginx:1.27-alpine"
kubectl -n "$NS" set image deployment/taskflow-web nginx=nginx:1.27-alpine
kubectl -n "$NS" rollout status deployment/taskflow-web --timeout=240s
kubectl -n "$NS" rollout history deployment/taskflow-web
UPDATED_IMAGE="$(kubectl -n "$NS" get deploy taskflow-web \
  -o jsonpath='{.spec.template.spec.containers[0].image}')"
check_updated="$UPDATED_IMAGE"
echo "  Imagen activa: $check_updated"

step "Paso 4 — despliegue roto, diagnóstico y rollback"
kubectl -n "$NS" set image deployment/taskflow-web "nginx=$BROKEN_IMAGE"
BROKEN_SEEN=0
deadline=$((SECONDS + 150))
while (( SECONDS < deadline )); do
  reasons="$(kubectl -n "$NS" get pods -l app=taskflow-web \
    -o jsonpath='{range .items[*].status.containerStatuses[*]}{.state.waiting.reason}{"\n"}{end}' \
    2>/dev/null || true)"
  if grep -Eq '^(ErrImagePull|ImagePullBackOff)$' <<<"$reasons"; then
    BROKEN_SEEN=1
    break
  fi
  sleep 3
done
kubectl -n "$NS" get pods -l app=taskflow-web -o wide
(( BROKEN_SEEN == 1 )) || die "no se observó ErrImagePull/ImagePullBackOff"
STABLE_AVAILABLE_DURING_FAILURE="$(kubectl -n "$NS" get deploy taskflow-web \
  -o jsonpath='{.status.availableReplicas}')"
[[ "$STABLE_AVAILABLE_DURING_FAILURE" == "3" ]] \
  || die "el despliegue roto dejó menos de 3 réplicas disponibles"
BROKEN_POD="$(kubectl -n "$NS" get pods -l app=taskflow-web \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.containers[0].image}{"\n"}{end}' \
  | awk -v image="$BROKEN_IMAGE" '$2 == image {print $1; exit}')"
if [[ -n "$BROKEN_POD" ]]; then
  kubectl -n "$NS" describe pod "$BROKEN_POD" | sed -n '/Events/,$p' | tail -20
fi

kubectl -n "$NS" rollout undo deployment/taskflow-web
kubectl -n "$NS" rollout status deployment/taskflow-web --timeout=240s
ROLLBACK_IMAGE="$(kubectl -n "$NS" get deploy taskflow-web \
  -o jsonpath='{.spec.template.spec.containers[0].image}')"
echo "  Imagen tras rollback: $ROLLBACK_IMAGE"

step "Paso 5 — canary 1/4 y Service común"
kubectl apply -f deployment-canary.yaml
kubectl -n "$NS" rollout status deployment/taskflow-web-canary --timeout=240s
cat > service-taskflow.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: taskflow-web-svc
  namespace: taskflow-lab
spec:
  type: ClusterIP
  selector:
    app: taskflow-web
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF
kubectl apply -f service-taskflow.yaml
wait_for_endpoints 4 90 || die "el Service no reunió los 4 endpoints"
kubectl -n "$NS" get deploy,pods -l app=taskflow-web -L version,track
kubectl -n "$NS" get svc,endpoints taskflow-web-svc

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

STABLE_READY="$(kubectl -n "$NS" get deploy taskflow-web -o jsonpath='{.status.readyReplicas}')"
CANARY_READY="$(kubectl -n "$NS" get deploy taskflow-web-canary -o jsonpath='{.status.readyReplicas}')"
CANARY_IMAGE="$(kubectl -n "$NS" get deploy taskflow-web-canary \
  -o jsonpath='{.spec.template.spec.containers[0].image}')"
SERVICE_SELECTOR="$(kubectl -n "$NS" get svc taskflow-web-svc -o jsonpath='{.spec.selector.app}')"
ENDPOINT_COUNT="$(ready_endpoints)"

check_eq "el Rolling Update llegó a nginx:1.27-alpine" "$check_updated" "nginx:1.27-alpine"
check_eq "se detectó el fallo de la imagen inexistente" "$BROKEN_SEEN" "1"
check_eq "las 3 réplicas estables siguieron disponibles durante el fallo" \
  "$STABLE_AVAILABLE_DURING_FAILURE" "3"
check_eq "el rollback restauró nginx:1.27-alpine" "$ROLLBACK_IMAGE" "nginx:1.27-alpine"
check_eq "hay 3 réplicas estables listas" "$STABLE_READY" "3"
check_eq "hay 1 réplica canary lista" "$CANARY_READY" "1"
check_eq "el canary usa nginx:1.27-alpine" "$CANARY_IMAGE" "nginx:1.27-alpine"
check_eq "el Service selecciona ambos Deployments" "$SERVICE_SELECTOR" "taskflow-web"
check_eq "el Service tiene 4 endpoints (75% estable / 25% canary)" "$ENDPOINT_COUNT" "4"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
