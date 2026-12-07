#!/usr/bin/env bash
# ============================================================================
# LAB 00 — Preparar el entorno del proyecto integrador
# Módulo: 08_app_integrador
#
# No despliega nada ni crea escenario propio: deja el terreno listo para los
# labs 01..05.
#   . verifica toolchain (docker, kubectl, helm, k3d, curl, python3)
#   . verifica que el clúster k3d responda y que exista el ingressClass traefik
#   . verifica el registry local (127.0.0.1:5000)
#   . HACE ALCANZABLE el registry desde los nodos del clúster (sin recrearlo)
#   . comprueba un pull real desde un nodo (o avisa que aún no hay imágenes)
#
# Requiere: docker + un cluster k3d y el registry del módulo 04 levantados.
# NO toca namespaces de la app, ni el stack de Gitea, ni el monitoring.
# ============================================================================
set -euo pipefail

TOOLS_DIR="/home/devops/devops-taskflow-tools"
REPO="/home/devops/devops-taskflow"
REGISTRY="127.0.0.1:5000"
REGISTRY_PORT="5000"
REGISTRY_CONTAINER="taskflow-cicd-registry"   # nombre preferido; si no, se busca
CLUSTER="tf-lab"
NS="taskflow-app"

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

step "Verificar toolchain"
command -v docker >/dev/null 2>&1 || die "falta docker"
for bin in kubectl helm k3d; do
  command -v "$bin" >/dev/null 2>&1 || export PATH="$TOOLS_DIR/bin:$PATH"
  command -v "$bin" >/dev/null 2>&1 || die "falta $bin"
done
command -v curl >/dev/null 2>&1 || die "falta curl"
command -v python3 >/dev/null 2>&1 || die "falta python3"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
echo "  docker:  $(docker --version)"
echo "  kubectl: $(kubectl version --client 2>/dev/null | head -1)"
echo "  helm:    $(helm version --short 2>/dev/null)"
echo "  k3d:     $(k3d version 2>/dev/null | head -1)"

step "Verificar el clúster ($CLUSTER) y el ingressClass"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde (¿KUBECONFIG correcto?)"
echo "  nodos listos: $(kubectl get nodes --no-headers 2>/dev/null | wc -l)"
kubectl get ingressclass traefik >/dev/null 2>&1 \
  || die "no existe el ingressClass traefik (¿cluster recreado sin Traefik?)"
echo "  ingressClass traefik OK"

step "Verificar el registry local ($REGISTRY)"
curl -s -m 3 "http://$REGISTRY/v2/" >/dev/null 2>&1 \
  || die "el registry en $REGISTRY no responde (¿levantaste el stack del módulo 04?)"
echo "  registry OK: $(curl -s -m 3 "http://$REGISTRY/v2/_catalog")"

step "Hacer alcanzable el registry desde los nodos del clúster"
# El registry vive fuera del clúster (red de Gitea). Los nodos de k3d están en
# la red k3d-tf-lab y NO ven el 127.0.0.1:5000 del host. Dos pasos aditivos,
# sin recrear el clúster:
#   1) conectar el contenedor del registry a la red k3d-tf-lab
#   2) decirle a containerd que ese host es HTTP (certs.d/hosts.toml)
# Sin el paso 2, containerd intenta HTTPS contra un registry HTTP y el pull
# falla con "server gave HTTP response to HTTPS client".
if docker network inspect "k3d-$CLUSTER" >/dev/null 2>&1; then
  # El registry puede llamarse distinto según cómo se levantó (el stack del
  # módulo 04 lo crea como taskflow-cicd-registry, pero puede ser tf-lab-registry
  # de una corrida anterior). Se busca por lo que importa: qué contenedor
  # publica el puerto del registry. Si se fija el nombre de antemano, el lab
  # falla en una máquina perfectamente válida.
  # Primero se identifica el contenedor real (puede no llamarse como el
  # preferido) y RECIÉN DESPUÉS se mira si ya está en la red: conectarlo dos
  # veces falla con "already exists in network".
  real="$(docker ps --format '{{.Names}}\t{{.Ports}}' \
          | awk -v p=":$REGISTRY_PORT->" '$0 ~ p {print $1; exit}')"
  if [[ -z "$real" ]]; then
    echo "  AVISO: no se encontró el contenedor del registry en el puerto $REGISTRY_PORT;" >&2
    echo "         los nodos no podrán bajar imágenes (¿registry fuera de Docker?)" >&2
  else
    REGISTRY_CONTAINER="$real"
    if docker network inspect "k3d-$CLUSTER" --format '{{range .Containers}}{{.Name}} {{end}}' \
         | grep -qw "$real"; then
      echo "  registry ($real) ya estaba en la red k3d-$CLUSTER"
    else
      docker network connect "k3d-$CLUSTER" "$real"
      echo "  registry ($real) conectado a la red k3d-$CLUSTER"
    fi
  fi

  for node in $(docker ps --filter "name=k3d-$CLUSTER-" --format '{{.Names}}' | grep -v serverlb); do
    docker exec "$node" sh -c "
      d='/var/lib/rancher/k3s/agent/etc/containerd/certs.d/$REGISTRY_CONTAINER:$REGISTRY_PORT'
      mkdir -p \"\$d\"
      printf 'server = \"http://$REGISTRY_CONTAINER:$REGISTRY_PORT\"\n\n[host.\"http://$REGISTRY_CONTAINER:$REGISTRY_PORT\"]\n  capabilities = [\"pull\", \"resolve\", \"push\"]\n' > \"\$d/hosts.toml\"
    " 2>/dev/null && echo "  certs.d configurado en $node"
  done
else
  echo "  AVISO: no se encontró la red k3d-$CLUSTER; se omite (¿cluster con otro nombre?)"
fi

step "Comprobar un pull real desde el clúster (sin caché)"
# Se verifica de verdad: si el nodo no puede bajar una imagen del registry, los
# labs 03..05 fallarían con ImagePullBackOff. Se usa una imagen ya publicada
# por el lab 02; si no existe todavía, se avisa y se sigue (el lab 02 la crea).
if curl -s -m 3 "http://$REGISTRY/v2/taskflow-api/tags/list" 2>/dev/null | grep -q '1\.0\.0'; then
  if docker exec "k3d-$CLUSTER-server-0" crictl pull taskflow-cicd-registry:5000/taskflow-api:1.0.0 >/dev/null 2>&1; then
    echo "  pull OK: containerd bajó taskflow-cicd-registry:5000/taskflow-api:1.0.0"
  else
    echo "  AVISO: el pull de prueba falló; revisá certs.d y la conexión de red"
  fi
else
  echo "  AVISO: todavía no hay taskflow-api:1.0.0 en el registry (lo crea el lab 02)"
fi

cat <<EOF

=================================================================
ENTORNO DEL PROYECTO INTEGRADOR LISTO
CLÚSTER:    $CLUSTER (ingressClass traefik)
REGISTRY:   $REGISTRY  (los nodos lo ven como $REGISTRY_CONTAINER:5000)
NAMESPACE:  $NS

Siguiente: LAB 01 — CI con Gitea Actions
  bash $REPO/08/soluciones/01_lab_ci_gitea_actions.answers.sh
=================================================================
EOF
