#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 10: agregar un nodo a k3d + cordon/drain
# Módulo: 03_kubernetes (cluster k3d 'tf-lab')
#
# Uso: bash soluciones/03_kubernetes/10_lab_agregar_nodo_k3d.answers.sh
# Crea: un nodo worker NUEVO (contenedor k3d-tf-lab-agent-extra-0), el
# namespace taskflow-add-node con 2 deployments y una label en el nodo.
# El nodo extra se borra con el cleanup del ejercicio.
# ============================================================================
set -euo pipefail
export PATH="/tmp/opencode/bin:$PATH"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/10_lab_agregar_nodo_k3d.sh"
WORK_DIR="/tmp/lab-k8s-add-node"
NS=taskflow-add-node
NEW_NODE=k3d-tf-lab-agent-extra-0

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v k3d >/dev/null || die "no hay k3d en PATH"
command -v kubectl >/dev/null || die "no hay kubectl en PATH"
kubectl config use-context k3d-tf-lab >/dev/null 2>&1 || die "no existe el contexto k3d-tf-lab"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster tf-lab no responde"

if [[ ! -f "$WORK_DIR/deploy-spread.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — estado inicial del cluster"
k3d node list | sed 's/^/  /'
kubectl get nodes | sed 's/^/  /'

step "Paso 2 — AGREGAR UN NODO WORKER al cluster k3d existente"
if docker inspect "$NEW_NODE" >/dev/null 2>&1; then
  echo "  el nodo $NEW_NODE ya existe (corrida anterior), se reutiliza"
else
  k3d node create tf-lab-agent-extra --cluster tf-lab --role agent --wait
fi
kubectl wait --for=condition=Ready "node/$NEW_NODE" --timeout=180s
# el nodo nuevo arranca sin las imágenes precargadas: se las inyectamos
docker save nginx:1.25-alpine | docker exec -i "$NEW_NODE" ctr images import - >/dev/null
echo "  imagen nginx importada en el nodo nuevo"
NODOS=$(kubectl get nodes --no-headers | wc -l)
kubectl get nodes | sed 's/^/  /'

step "Paso 3 — etiquetar el nodo nuevo"
kubectl label node "$NEW_NODE" tf.lab/nodo=extra --overwrite >/dev/null
kubectl get nodes -L tf.lab/nodo | sed 's/^/  /'

step "Paso 4 — app repartida entre los nodos"
kubectl apply -f deploy-spread.yaml >/dev/null
kubectl -n "$NS" rollout status deployment/web-spread --timeout=180s
kubectl -n "$NS" get pods -o wide | sed 's/^/  /'

step "Paso 5 — forzar pods al nodo nuevo con nodeSelector + label"
kubectl apply -f deploy-pin-nodo-nuevo.yaml >/dev/null
kubectl -n "$NS" rollout status deployment/web-pin --timeout=180s
PIN_NODOS=$(kubectl -n "$NS" get pods -l app=web-pin -o jsonpath='{.items[*].spec.nodeName}')
echo "  web-pin corre en: $PIN_NODOS"

step "Paso 6 — CORDON: SchedulingDisabled"
kubectl cordon "$NEW_NODE" >/dev/null
CORDON_STATE=$(kubectl get node "$NEW_NODE" --no-headers | awk '{print $2}')
echo "  estado del nodo: $CORDON_STATE"

step "Paso 7 — DRAIN: desalojar los pods del nodo"
kubectl drain "$NEW_NODE" --ignore-daemonsets --delete-emptydir-data --force --timeout=120s
sleep 5
echo "  pods de aplicaciones que quedaron en $NEW_NODE:"
kubectl get pods -A -o wide --field-selector "spec.nodeName=$NEW_NODE" --no-headers 2>/dev/null | grep -v 'kube-system' | sed 's/^/  /' || echo "    (ninguno)"
PIN_TRAS_DRAIN=$(kubectl -n "$NS" get pods -l app=web-pin --no-headers | awk '{print $3}' | sort -u | tr '\n' ' ')
echo "  fases de web-pin tras el drain: $PIN_TRAS_DRAIN (Pending: su nodeSelector sólo admite el nodo acordonado)"

step "Paso 8 — UNCORDON: el nodo vuelve a recibir pods"
kubectl uncordon "$NEW_NODE" >/dev/null
kubectl -n "$NS" rollout status deployment/web-pin --timeout=180s
PIN_FINAL=$(kubectl -n "$NS" get pods -l app=web-pin -o jsonpath='{.items[*].spec.nodeName}')
echo "  web-pin otra vez Running en: $PIN_FINAL"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el cluster quedó con 3 nodos o más"       '[[ "$NODOS" -ge 3 ]]'
check "el nodo nuevo existe en k3d"              'docker inspect k3d-tf-lab-agent-extra-0 >/dev/null 2>&1'
check "el nodo tiene la label tf.lab/nodo=extra" '[[ "$(kubectl get node k3d-tf-lab-agent-extra-0 -o jsonpath="{.metadata.labels.tf\.lab/nodo}")" == "extra" ]]'
check "web-pin quedó SOLO en el nodo nuevo"      '[[ "$PIN_NODOS" == "k3d-tf-lab-agent-extra-0 k3d-tf-lab-agent-extra-0" ]]'
check "el cordon mostró SchedulingDisabled"      '[[ "$CORDON_STATE" == *"SchedulingDisabled"* ]]'
check "tras el drain web-pin quedó Pending"      'echo "$PIN_TRAS_DRAIN" | grep -q Pending'
check "tras el uncordon web-pin volvió al nodo"  '[[ "$PIN_FINAL" == "k3d-tf-lab-agent-extra-0 k3d-tf-lab-agent-extra-0" ]]'
check "el nodo quedó sin SchedulingDisabled"     '! kubectl get node k3d-tf-lab-agent-extra-0 --no-headers | grep -q SchedulingDisabled'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
