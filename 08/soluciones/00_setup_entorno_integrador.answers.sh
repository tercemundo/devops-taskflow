#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 00 (08_app_integrador): preparar el entorno
#
# Verifica que el entorno pueda sostener los labs 01..05:
#   . toolchain presente (docker, kubectl, helm, k3d, curl, python3)
#   . clúster k3d responde y tiene el ingressClass traefik
#   . registry local en 127.0.0.1:5000 responde /v2/
#   . el registry está en la red k3d-tf-lab (alcanzable desde los nodos)
#   . certs.d HTTP configurado en cada nodo (si no, HTTPS contra registry HTTP)
#   . pull REAL desde un nodo (no sólo desde el host)
#
# Re-ejecutable e idempotente: repara la conectividad si falta.
# No crea namespaces de la app ni toca Gitea/monitoring.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/00_setup_entorno_integrador.sh"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
REGISTRY="127.0.0.1:5000"
REGISTRY_CONTAINER="taskflow-cicd-registry"   # nombre preferido; si no, se busca
REGISTRY_PORT="5000"
CLUSTER="tf-lab"
K3D_NET="k3d-$CLUSTER"

export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

step "Paso 1 — toolchain"
for bin in docker kubectl helm k3d curl python3; do
  if command -v "$bin" >/dev/null 2>&1; then
    ok "$bin presente"
  else
    check "$bin presente" false
  fi
done

step "Paso 2 — clúster k3d y ingressClass"
if kubectl cluster-info >/dev/null 2>&1; then
  n="$(kubectl get nodes --no-headers 2>/dev/null | wc -l)"
  ok "el clúster responde ($n nodos)"
else
  check "el clúster responde" false
fi
if kubectl get ingressclass traefik >/dev/null 2>&1; then
  ok "ingressClass traefik existe"
else
  check "ingressClass traefik existe" false
fi

step "Paso 3 — registry local"
if curl -s -m 3 "http://$REGISTRY/v2/" | grep '200 OK' >/dev/null 2>/dev/null || \
   curl -s -m 3 -o /dev/null -w '%{http_code}' "http://$REGISTRY/v2/" | grep 200 >/dev/null; then
  ok "registry responde en $REGISTRY"
else
  check "registry responde" false
fi

step "Paso 4 — el registry es alcanzable desde los nodos"
if docker network inspect "$K3D_NET" >/dev/null 2>&1; then
  # Se identifica el contenedor real: puede llamarse distinto del nombre que
  # esperan los manifiestos (taskflow-cicd-registry). El alias DNS se pone al
  # conectar, y Docker no permite agregarlo a un endpoint existente: hay que
  # reconectar. El puerto del host vive en la red bridge, no se pierde.
  real="$(docker ps --format '{{.Names}}\t{{.Ports}}' \
          | awk -v p=":$REGISTRY_PORT->" '$0 ~ p {print $1; exit}')"
  if [[ -z "$real" ]]; then
    check "hay un contenedor publicando el puerto $REGISTRY_PORT" false
  else
    if docker network inspect "$K3D_NET" --format '{{range .Containers}}{{.Name}} {{end}}' \
         | grep -qw "$real"; then
      docker network disconnect "$K3D_NET" "$real" >/dev/null 2>&1 || true
    fi
    if docker network connect --alias "$REGISTRY_CONTAINER" "$K3D_NET" "$real" 2>/dev/null; then
      ok "registry ($real) en la red $K3D_NET como $REGISTRY_CONTAINER"
    else
      check "conectar registry con alias" false
    fi
  fi
else
  check "existe la red $K3D_NET" false
fi

step "Paso 5 — certs.d HTTP en cada nodo"
for node in $(docker ps --filter "name=k3d-$CLUSTER-" --format '{{.Names}}' | grep -v serverlb); do
  if docker exec "$node" sh -c "test -f '/var/lib/rancher/k3s/agent/etc/containerd/certs.d/$REGISTRY_CONTAINER:$REGISTRY_PORT/hosts.toml'" 2>/dev/null; then
    ok "$node tiene certs.d"
  else
    warn "$node sin certs.d: se configura"
    docker exec "$node" sh -c "
      d='/var/lib/rancher/k3s/agent/etc/containerd/certs.d/$REGISTRY_CONTAINER:$REGISTRY_PORT'
      mkdir -p \"\$d\"
      printf 'server = \"http://$REGISTRY_CONTAINER:$REGISTRY_PORT\"\n\n[host.\"http://$REGISTRY_CONTAINER:$REGISTRY_PORT\"]\n  capabilities = [\"pull\", \"resolve\", \"push\"]\n' > \"\$d/hosts.toml\"
    " 2>/dev/null && ok "$node configurado" || check "certs.d en $node" false
  fi
done

step "Paso 6 — pull REAL desde un nodo"
# Se usa una imagen del lab 02 si existe; si no, se avisa (no es fallo del lab 00).
if curl -s -m 3 "http://$REGISTRY/v2/taskflow-api/tags/list" | grep -q '"1\.0\.0"'; then
  if docker exec "k3d-$CLUSTER-server-0" \
       crictl pull "$REGISTRY_CONTAINER:$REGISTRY_PORT/taskflow-api:1.0.0" >/dev/null 2>&1; then
    ok "containerd bajó taskflow-api:1.0.0 del registry"
  else
    check "pull real desde el nodo" false
  fi
else
  warn "aún no hay taskflow-api:1.0.0 en el registry (lo publica el lab 02)"
  warn "el pull real se verifica en el lab 02/03"
fi

echo
if (( fail )); then
  printf '\033[31mRESULTADO: hubo fallas\033[0m\n'; exit 1
fi
printf '\033[32mRESULTADO: entorno listo para los labs 01..05\033[0m\n'
printf '\033[32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m\n'
printf 'Siguiente: bash %s/01_lab_ci_gitea_actions.answers.sh\n' "$HERE"
