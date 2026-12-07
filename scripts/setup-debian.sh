#!/usr/bin/env bash
# ============================================================================
# SETUP — devops-taskflow (Debian 12 "bookworm")
#
# Deja la máquina lista para TODO el curso: toolchain completa, usuario `devops`
# y el clúster k3d `tf-lab` con Traefik.
#
# Uso (en una VM Debian 12 recién instalada):
#     sudo bash scripts/setup-debian.sh
#
# El script se re-ejecuta solo como el usuario `devops` después de instalarlo,
# así que conviene lanzarlo con sudo desde cualquier usuario.
#
# Es idempotente: se puede correr de nuevo sin romper nada. No borra ni recrea
# el clúster si ya existe, ni toca los datos de Docker.
#
# Variables opcionales:
#   DEVOPS_USER=devops      usuario dueño del entorno
#   CLUSTER_NAME=tf-lab     nombre del clúster k3d
#   INGRESS_PORT=18082      puerto del host para Traefik (80 del serverlb)
#   API_PORT=16443          puerto del host para la API de Kubernetes
#   SKIP_CLUSTER=1          instala herramientas pero no crea el clúster
#   WITH_MONITORING=1       instala el stack de observabilidad completo
#                           (Prometheus/Grafana/Alertmanager + Loki + Tempo +
#                           Promtail; sólo módulo 09; ~1.6 GiB de RAM)
# ============================================================================
set -euo pipefail

DEVOPS_USER="${DEVOPS_USER:-devops}"
CLUSTER_NAME="${CLUSTER_NAME:-tf-lab}"
INGRESS_PORT="${INGRESS_PORT:-18082}"
API_PORT="${API_PORT:-16443}"
SKIP_CLUSTER="${SKIP_CLUSTER:-0}"
WITH_MONITORING="${WITH_MONITORING:-0}"

# Versiones fijadas: el curso se probó con estas. Subirlas es opcional, pero
# Helm 4 es requisito (los labs usan --take-ownership, que no existe en Helm 3).
HELM_VERSION="v4.3.2"
K3D_VERSION="v5.9.0"
KIND_VERSION="v0.24.0"
TERRAFORM_VERSION="1.17.3"
ACTIONLINT_VERSION="1.7.12"
ACT_VERSION="0.2.99"
GT_VERSION="2.1.0"
NODE_MAJOR="22"

STEP=0
TOTAL_STEPS=13
step() { STEP=$((STEP + 1)); printf '\n=== [%d/%d] %s ===\n' "$STEP" "$TOTAL_STEPS" "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '    AVISO: %s\n' "$*" >&2; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 0. Asegurar que se corre como el usuario devops (y que existe)
# ---------------------------------------------------------------------------
if [[ "$(id -un)" != "$DEVOPS_USER" ]]; then
  [[ "$(id -u)" -eq 0 ]] || die "corré el script con sudo:  sudo bash $0"

  printf '==> Preparando el usuario %s\n' "$DEVOPS_USER"
  if ! id -u "$DEVOPS_USER" >/dev/null 2>&1; then
    apt-get update -qq
    apt-get install -y -qq sudo >/dev/null
    adduser --disabled-password --gecos "" "$DEVOPS_USER"
    printf '    usuario %s creado\n' "$DEVOPS_USER"
  else
    printf '    el usuario %s ya existe\n' "$DEVOPS_USER"
  fi
  usermod -aG sudo "$DEVOPS_USER"
  # sudo sin contraseña: la VM es de laboratorio y los scripts llaman a sudo
  # desde procesos no interactivos (por ejemplo, dentro de Makefiles o CI).
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$DEVOPS_USER" > "/etc/sudoers.d/90-$DEVOPS_USER"
  chmod 0440 "/etc/sudoers.d/90-$DEVOPS_USER"

  REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # El repo tiene que vivir en el home del usuario para que las rutas del curso
  # (/home/devops/devops-taskflow) coincidan sin parchear 72 archivos.
  TARGET="$REPO_DIR"
  if [[ "$REPO_DIR" != "/home/$DEVOPS_USER/"* ]]; then
    TARGET="/home/$DEVOPS_USER/devops-taskflow"
    printf '==> Ubicando el repo en %s (las rutas del curso son absolutas)\n' "$TARGET"
    mkdir -p "/home/$DEVOPS_USER"
    if [[ -e "$TARGET" ]]; then
      # No se pisa: si ya hay algo ahí, el usuario decide. Abortar es lo seguro.
      if [[ -f "$TARGET/scripts/setup-debian.sh" ]]; then
        printf '    %s ya existe y parece un repo del curso; se usa ese\n' "$TARGET"
      else
        die "$TARGET ya existe y no parece el repo del curso. Movelo a mano y volvé a correr el script."
      fi
    else
      cp -a "$REPO_DIR" "$TARGET"
      printf '    copiado. El original en %s queda intacto (podés borrarlo).\n' "$REPO_DIR"
    fi
  fi
  chown -R "$DEVOPS_USER:$DEVOPS_USER" "$TARGET"

  printf '==> Re-ejecutando como %s\n' "$DEVOPS_USER"
  exec sudo -u "$DEVOPS_USER" -H \
    env DEVOPS_USER="$DEVOPS_USER" CLUSTER_NAME="$CLUSTER_NAME" \
        INGRESS_PORT="$INGRESS_PORT" API_PORT="$API_PORT" \
        SKIP_CLUSTER="$SKIP_CLUSTER" WITH_MONITORING="$WITH_MONITORING" \
    bash "$TARGET/scripts/setup-debian.sh"
fi

REPO="/home/$DEVOPS_USER/devops-taskflow"
TOOLS_DIR="/home/$DEVOPS_USER/devops-taskflow-tools"
ARCH="$(dpkg --print-architecture)"          # amd64 | arm64
SUDO="sudo"

[[ "$ARCH" == "amd64" ]] || warn "arquitectura $ARCH: algunas herramientas pueden no tener binario precompilado."

# Un locale heredado por SSH (p. ej. LC_TIME=es_AR.UTF-8) que no está generado en
# la máquina rompe a Ansible con "unsupported locale setting". sshd reenvía LANG y
# LC_* (AcceptEnv), así que el setup puede recibir locales del cliente que aquí no
# existen. Se valida variable por variable y se descartan sólo las que faltan.
#
# 'locale -a' lista los nombres sin codificación (en_US.utf8), mientras que las
# variables usan en_US.UTF-8: hay que normalizar ambos lados antes de comparar.
locale_available() {
  local want avail
  want="$(printf '%s' "${1%%.*}" | tr '[:upper:]' '[:lower:]' | tr -d '-')"
  [[ -n "$want" ]] || return 1
  while read -r avail; do
    avail="$(printf '%s' "${avail%%.*}" | tr '[:upper:]' '[:lower:]' | tr -d '-')"
    [[ "$avail" == "$want" ]] && return 0
  done < <(locale -a 2>/dev/null)
  return 1
}

fix_locale() {
  local var val dropped=()
  for var in LC_ALL LANG LC_CTYPE LC_NUMERIC LC_TIME LC_COLLATE LC_MONETARY \
             LC_MESSAGES LC_PAPER LC_NAME LC_ADDRESS LC_TELEPHONE \
             LC_MEASUREMENT LC_IDENTIFICATION; do
    val="${!var:-}"
    [[ -n "$val" ]] || continue
    if ! locale_available "$val"; then
      unset "$var"
      dropped+=("$var=$val")
    fi
  done
  if (( ${#dropped[@]} )); then
    # Garantiza un locale consistente para el resto del script: LANG siempre
    # definido y C.UTF-8 existe en Debian 12 por defecto.
    [[ -n "${LANG:-}" ]] || export LANG=C.UTF-8
    warn "locale(s) heredado(s) no disponible(s) en esta máquina, descartados: ${dropped[*]}"
  fi
}
fix_locale

# ---------------------------------------------------------------------------
step "Utilidades base del sistema"
# ---------------------------------------------------------------------------
export DEBIAN_FRONTEND=noninteractive
$SUDO apt-get update -qq
$SUDO apt-get install -y -qq \
  curl wget git jq unzip zip gnupg ca-certificates lsb-release \
  apt-transport-https software-properties-common \
  python3 python3-pip python3-venv \
  python3-yaml \
  build-essential make shellcheck netcat-openbsd iproute2 \
  rsync ca-certificates 2>/dev/null
info "base instalada"

# ---------------------------------------------------------------------------
step "Docker Engine + compose plugin"
# ---------------------------------------------------------------------------
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  info "docker ya presente: $(docker --version)"
else
  $SUDO install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg \
    | $SUDO gpg --dearmor -o /etc/apt/keyrings/docker.gpg --yes
  $SUDO chmod a+r /etc/apt/keyrings/docker.gpg
  echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian \
$(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    | $SUDO tee /etc/apt/sources.list.d/docker.list >/dev/null
  $SUDO apt-get update -qq
  $SUDO apt-get install -y -qq \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  info "docker instalado: $(docker --version)"
fi
$SUDO usermod -aG docker "$DEVOPS_USER"
# El daemon recién instalado puede tardar unos segundos en crear el socket; si se
# consulta demasiado pronto, el chequeo falla y el script elige un camino que no
# corresponde. Se espera explícitamente.
for _ in $(seq 1 30); do
  docker info >/dev/null 2>&1 && break
  sleep 1
done
if ! docker info >/dev/null 2>&1; then
  # Corriendo como root el socket siempre es accesible, así que esto sólo puede
  # pasar por una instalación fallida del daemon: mejor abortar que seguir.
  die "el daemon de Docker no responde. Revisá 'sudo systemctl status docker' y volvé a correr el script."
fi

# ---------------------------------------------------------------------------
step "kubectl"
# ---------------------------------------------------------------------------
if command -v kubectl >/dev/null 2>&1; then
  info "kubectl ya presente: $(kubectl version --client 2>/dev/null | head -1)"
else
  KUBECTL_VER="$(curl -L -s https://dl.k8s.io/release/stable.txt)"
  curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/${KUBECTL_VER}/bin/linux/${ARCH}/kubectl"
  $SUDO install -m 0755 /tmp/kubectl /usr/local/bin/kubectl && rm -f /tmp/kubectl
  info "kubectl instalado: $KUBECTL_VER"
fi

# ---------------------------------------------------------------------------
step "k3d (runtime de Kubernetes del curso)"
# ---------------------------------------------------------------------------
if command -v k3d >/dev/null 2>&1; then
  info "k3d ya presente: $(k3d version 2>/dev/null | head -1)"
else
  curl -fsSLo /tmp/k3d \
    "https://github.com/k3d-io/k3d/releases/download/${K3D_VERSION}/k3d-linux-${ARCH}"
  $SUDO install -m 0755 /tmp/k3d /usr/local/bin/k3d && rm -f /tmp/k3d
  info "k3d instalado: $K3D_VERSION"
fi

# ---------------------------------------------------------------------------
step "Helm 4 (obligatorio: los labs usan --take-ownership)"
# ---------------------------------------------------------------------------
if command -v helm >/dev/null 2>&1 && helm version --short 2>/dev/null | grep -q '^v4\.'; then
  info "helm 4 ya presente: $(helm version --short)"
else
  # Se descarga el binario directo: el instalador get-helm-3 trae Helm 3 y el
  # curso necesita Helm 4 para adoptar recursos existentes en el lab de GitOps.
  curl -fsSLo /tmp/helm.tgz "https://get.helm.sh/helm-${HELM_VERSION}-linux-${ARCH}.tar.gz"
  tar -xzf /tmp/helm.tgz -C /tmp
  $SUDO install -m 0755 "/tmp/linux-${ARCH}/helm" /usr/local/bin/helm
  rm -rf /tmp/helm.tgz "/tmp/linux-${ARCH}"
  info "helm instalado: $(helm version --short)"
fi

# ---------------------------------------------------------------------------
step "Kind y Terraform"
# ---------------------------------------------------------------------------
if command -v kind >/dev/null 2>&1; then
  info "kind ya presente: $(kind --version)"
else
  curl -fsSLo /tmp/kind \
    "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${ARCH}"
  $SUDO install -m 0755 /tmp/kind /usr/local/bin/kind && rm -f /tmp/kind
  info "kind instalado: $KIND_VERSION"
fi

if command -v terraform >/dev/null 2>&1; then
  info "terraform ya presente: $(terraform version | head -1)"
else
  curl -fsSLo /tmp/tf.zip \
    "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${ARCH}.zip"
  unzip -qo /tmp/tf.zip -d /tmp && rm -f /tmp/tf.zip
  $SUDO install -m 0755 /tmp/terraform /usr/local/bin/terraform && rm -f /tmp/terraform
  info "terraform instalado: $TERRAFORM_VERSION"
fi
# Caché de providers: evita volver a descargar ~300 MB en cada lab de Terraform.
mkdir -p "$TOOLS_DIR/terraform-plugin-cache"
export TF_PLUGIN_CACHE_DIR="$TOOLS_DIR/terraform-plugin-cache"

# ---------------------------------------------------------------------------
step "Node.js + npm (necesario para el frontend del módulo 10)"
# ---------------------------------------------------------------------------
if command -v npm >/dev/null 2>&1 && [[ "$(node -v | sed 's/^v//;s/\..*//')" -ge 18 ]]; then
  info "node ya presente: $(node -v) / npm $(npm -v)"
else
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | $SUDO -E bash -
  $SUDO apt-get install -y -qq nodejs
  info "node instalado: $(node -v) / npm $(npm -v)"
fi

# ---------------------------------------------------------------------------
step "Acciones y supply chain: actionlint, act, gt (Gitea CLI), trivy"
# ---------------------------------------------------------------------------
mkdir -p "$TOOLS_DIR/bin"

if ! command -v actionlint >/dev/null 2>&1; then
  if curl -fsSLo /tmp/al.tgz \
      "https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_linux_${ARCH}.tar.gz" 2>/dev/null; then
    tar -xzf /tmp/al.tgz -C /tmp actionlint 2>/dev/null && install -m 0755 /tmp/actionlint "$TOOLS_DIR/bin/actionlint"
    rm -f /tmp/al.tgz /tmp/actionlint
    info "actionlint instalado: $ACTIONLINT_VERSION"
  else
    warn "no se pudo descargar actionlint (opcional: el lab 06 solo lo usa si existe)"
  fi
else
  info "actionlint ya presente"
fi

if ! command -v act >/dev/null 2>&1; then
  if curl -fsSLo /tmp/act.tgz \
      "https://github.com/nektos/act/releases/download/v${ACT_VERSION}/act_Linux_x86_64.tar.gz" 2>/dev/null; then
    tar -xzf /tmp/act.tgz -C /tmp act 2>/dev/null && install -m 0755 /tmp/act "$TOOLS_DIR/bin/act"
    rm -f /tmp/act.tgz /tmp/act
    info "act instalado: $ACT_VERSION"
  else
    warn "no se pudo descargar act (opcional)"
  fi
else
  info "act ya presente"
fi

if ! command -v gt >/dev/null 2>&1; then
  # OJO: el asset se llama "gitea-cli-<ver>-linux-<arch>", no "gt_<ver>_...".
  if curl -fsSLo /tmp/gt \
      "https://gitea.com/gitea/cli/releases/download/v${GT_VERSION}/gitea-cli-${GT_VERSION}-linux-${ARCH}" 2>/dev/null; then
    install -m 0755 /tmp/gt "$TOOLS_DIR/bin/gt" && rm -f /tmp/gt
    info "gt (Gitea CLI) instalado: $GT_VERSION"
  else
    warn "no se pudo descargar gt (opcional: el lab 06 lo usa si existe)"
  fi
else
  info "gt ya presente"
fi

if ! command -v trivy >/dev/null 2>&1; then
  curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh \
    | $SUDO sh -s -- -b /usr/local/bin >/dev/null 2>&1 \
    && info "trivy instalado" || warn "no se pudo instalar trivy (opcional)"
else
  info "trivy ya presente"
fi

# ---------------------------------------------------------------------------
step "Ansible en venv (los labs 05 y 07 usan $TOOLS_DIR/venvs/ansible)"
# ---------------------------------------------------------------------------
ANSIBLE_VENV="$TOOLS_DIR/venvs/ansible"
if [[ -x "$ANSIBLE_VENV/bin/ansible-playbook" ]]; then
  info "venv de ansible ya presente: $("$ANSIBLE_VENV/bin/ansible" --version 2>/dev/null | head -1)"
else
  python3 -m venv "$ANSIBLE_VENV"
  "$ANSIBLE_VENV/bin/pip" install -q --upgrade pip
  "$ANSIBLE_VENV/bin/pip" install -q ansible-core ansible-lint
  info "venv de ansible creado"
fi
# community.general: la usan los roles de hardening de los labs 05 y 07.
if ! "$ANSIBLE_VENV/bin/ansible-galaxy" collection list 2>/dev/null | grep -q community.general; then
  # ansible-galaxy no acepta -q: se silencia la salida normal sin ocultar errores.
  "$ANSIBLE_VENV/bin/ansible-galaxy" collection install community.general >/dev/null
  info "colección community.general instalada"
else
  info "community.general ya presente"
fi

# ---------------------------------------------------------------------------
step "Estructura de $TOOLS_DIR y perfil de shell"
# ---------------------------------------------------------------------------
mkdir -p "$TOOLS_DIR"/{bin,venvs,logs,helm,chart-values,recordings}
chmod 0755 "$TOOLS_DIR"
$SUDO chown -R "$DEVOPS_USER:$DEVOPS_USER" "$TOOLS_DIR"

# PATH + KUBECONFIG. Importante: el bloque se inserta AL PRINCIPIO de .bashrc.
# El .bashrc de Debian arranca con un guard que corta las shells no interactivas
# ('case $- in *i*) ;; *) return;; esac'); cualquier export agregado al final
# nunca se aplica en `bash -c`, `bash -lc` ni en scripts, y herramientas que
# viven sólo en $TOOLS_DIR/bin (gt, actionlint) quedan invisibles.
BASHRC="/home/$DEVOPS_USER/.bashrc"
PROFILE_D="/etc/profile.d/devops-taskflow.sh"

PROFILE_BLOCK=$(cat <<EOF
# --- devops-taskflow -------------------------------------------------------
# Debe quedar antes del guard de shell no interactiva de Debian.
export PATH="$TOOLS_DIR/bin:\$PATH"
export KUBECONFIG="$TOOLS_DIR/kubeconfig"
export TF_PLUGIN_CACHE_DIR="$TOOLS_DIR/terraform-plugin-cache"
# ---------------------------------------------------------------------------
EOF
)

# Quita una versión previa del bloque, sin importar dónde esté, para que la
# reubicación sea idempotente.
strip_block() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  awk '
    /^# --- devops-taskflow -+$/ { skip = 1; next }
    skip && /^# -+$/           { skip = 0; next }
    !skip
  ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
}

if [[ -f "$BASHRC" ]]; then
  strip_block "$BASHRC"
  { printf '%s\n\n' "$PROFILE_BLOCK"; cat "$BASHRC"; } > "$BASHRC.tmp" \
    && mv "$BASHRC.tmp" "$BASHRC"
  chown "$DEVOPS_USER:$DEVOPS_USER" "$BASHRC"
  info "PATH y KUBECONFIG configurados al inicio de $BASHRC"
fi

# Login shells no leen .bashrc: se cubre también vía /etc/profile.d.
# Escribir ahí requiere root; el script corre como $DEVOPS_USER, así que va por $SUDO.
PROFILE_TMP="$(mktemp)"
printf '%s\n' "$PROFILE_BLOCK" > "$PROFILE_TMP"
$SUDO install -m 0644 -o root -g root "$PROFILE_TMP" "$PROFILE_D"
rm -f "$PROFILE_TMP"
info "PATH y KUBECONFIG exportados en $PROFILE_D"

# ---------------------------------------------------------------------------
step "Clúster k3d '$CLUSTER_NAME' (1 server + 2 agents + Traefik)"
# ---------------------------------------------------------------------------
KUBECONFIG_FILE="$TOOLS_DIR/kubeconfig"
if [[ "$SKIP_CLUSTER" == "1" ]]; then
  info "omitido por SKIP_CLUSTER=1"
elif command -v k3d >/dev/null 2>&1 && k3d cluster list 2>/dev/null | grep -q "^${CLUSTER_NAME}\b"; then
  info "el clúster $CLUSTER_NAME ya existe; no se toca"
else
  # Por qué estos flags:
  #   --agents 2                 los labs de taints/affinity/drain necesitan 2 agents
  #   -p INGRESS:80@loadbalancer Traefik queda accesible desde el host
  #   -p API:6443@server         API en un puerto fijo (el curso usa $API_PORT)
  #   --wait                     no sigue hasta que el API responda
  k3d cluster create "$CLUSTER_NAME" \
    --agents 2 \
    --api-port "$API_PORT" \
    -p "${INGRESS_PORT}:80@loadbalancer" \
    --wait
  info "clúster $CLUSTER_NAME creado"
fi

if command -v k3d >/dev/null 2>&1 && k3d cluster list 2>/dev/null | grep -q "^${CLUSTER_NAME}\b"; then
  # Kubeconfig propio del curso, separado del ~/.kube/config del usuario.
  k3d kubeconfig get "$CLUSTER_NAME" > "$KUBECONFIG_FILE.tmp"
  # El server puede salir con la IP del contenedor: se normaliza a loopback,
  # que es lo que funciona desde el host y es estable entre reinicios.
  sed -i -E "s#server: https://[^ ]+#server: https://127.0.0.1:${API_PORT}#" "$KUBECONFIG_FILE.tmp"
  mv "$KUBECONFIG_FILE.tmp" "$KUBECONFIG_FILE"
  chmod 0600 "$KUBECONFIG_FILE"
  info "kubeconfig escrito en $KUBECONFIG_FILE"

  # k3d termina cuando el API responde, pero Traefik se instala después con un
  # HelmJob interno y puede tardar ~30 s más. Sin esta espera, la verificación
  # final falla por carrera aunque el clúster esté perfecto.
  export KUBECONFIG="$KUBECONFIG_FILE"
  for _ in $(seq 1 60); do
    kubectl get ingressclass traefik >/dev/null 2>&1 && break
    sleep 2
  done
  kubectl get ingressclass traefik >/dev/null 2>&1 \
    && info "Traefik listo (ingressClass traefik)" \
    || warn "Traefik todavía no publicó su ingressClass; puede tardar unos segundos más"
fi

# ---------------------------------------------------------------------------
step "Monitoring (opcional, sólo módulo 09)"
# ---------------------------------------------------------------------------
# Todo el stack de observabilidad: Prometheus, Grafana, Alertmanager, Loki,
# Tempo y el Promtail que lleva los logs de los pods a Loki. Pesa ~1.6 GiB de
# RAM y ~1.5 GB de imágenes en disco, así que sólo se instala con
# WITH_MONITORING=1: con 4 GB conviene saltearlo.
#
# Loki y Tempo no son opcionales dentro del módulo: el lab 01 cuenta errores
# 500 leyendo de Loki, el 05 consulta LogQL y el 07 manda trazas a Tempo.
# Promtail es el que hace que Loki tenga algo que consultar — sin él, Loki
# responde vacío y esos tres labs fallan con "no devolvió logs".
if [[ "${WITH_MONITORING:-0}" == "1" ]]; then
  export KUBECONFIG="$KUBECONFIG_FILE"
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
  helm repo add grafana https://grafana.github.io/helm-charts >/dev/null 2>&1 || true
  helm repo update >/dev/null 2>&1 || true

  # Promtail taylea los logs de todos los pods. El default del chart no llega:
  # con todos los contenedores del curso agota los file descriptors de inotify
  # y muere con "too many open files". Se sube el límite antes de arrancarlo.
  if command -v sysctl >/dev/null 2>&1; then
    sudo sysctl -w fs.inotify.max_user_instances=1024 \
                 fs.inotify.max_user_watches=1048576 >/dev/null 2>&1 || true
  fi

  helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
    --namespace monitoring --create-namespace \
    --set prometheus.prometheusSpec.retention=2d \
    --set grafana.persistence.enabled=false \
    --wait --timeout 15m >/dev/null
  info "kube-prometheus-stack instalado en monitoring"

  # Loki en modo single-binary y sin minio: el curso no necesita almacenar
  # nada entre reinicios, y con 4 GB no entra un backend distribuido.
  # useTestSchema porque el chart exige un schema_config propio y para este
  # uso no aporta; persistence apagada por lo mismo.
  helm upgrade --install loki grafana/loki \
    --namespace monitoring \
    --set deploymentMode=SingleBinary \
    --set loki.useTestSchema=true \
    --set loki.auth_enabled=false \
    --set loki.commonConfig.replication_factor=1 \
    --set loki.singleBinary.replicas=1 \
    --set loki.storage.bucketNames.chunks=chunks \
    --set loki.storage.bucketNames.index=index \
    --set loki.storage.bucketNames.rules=rules \
    --set loki.storage.bucketNames.ruler=ruler \
    --set backend.replicas=0 --set read.replicas=0 --set write.replicas=0 \
    --set gateway.enabled=false \
    --set chunksCache.enabled=false --set resultsCache.enabled=false \
    --set minio.enabled=false \
    --set persistence.enabled=false \
    --wait --timeout 10m >/dev/null
  info "Loki instalado en monitoring"

  # Tempo con storage local efímero. Los puertos 3200 (API) y 4318 (OTLP HTTP)
  # son los que consulta el lab 07: si no existen, ese lab aborta.
  helm upgrade --install tempo grafana/tempo \
    --namespace monitoring \
    --set tempo.storage.trace.backend=local \
    --set tempo.storage.trace.local.path=/var/tempo/traces \
    --set tempo.singleBinary.resources.requests.memory=256Mi \
    --set gateway.enabled=false \
    --wait --timeout 10m >/dev/null
  info "Tempo instalado en monitoring"

  # config.clients es una LISTA en este chart: pasarlo como mapa falla con
  # "cannot unmarshal !!map into []client.Config".
  helm upgrade --install promtail grafana/promtail \
    --namespace monitoring \
    --set-json 'config.clients=[{"url":"http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/push"}]' \
    --set resources.requests.cpu=25m \
    --set resources.requests.memory=64Mi \
    --wait --timeout 8m >/dev/null
  info "Promtail instalado en monitoring (envía los logs de los pods a Loki)"
else
  info "omitido. Para el módulo 09:  WITH_MONITORING=1 sudo -E bash $0"
fi

# ---------------------------------------------------------------------------
step "Verificación final"
# ---------------------------------------------------------------------------
export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="$KUBECONFIG_FILE"
FAILS=0
check() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then
    printf '    OK    %s\n' "$name"
  else
    printf '    FALLA %s\n' "$name"; FAILS=$((FAILS + 1))
  fi
}
check "docker"            bash -c 'docker info >/dev/null 2>&1 || sg docker -c "docker info"'
check "docker compose"    bash -c 'docker compose version >/dev/null 2>&1 || sg docker -c "docker compose version"'
check "kubectl"           kubectl version --client
check "k3d"               k3d version
check "helm 4"            bash -c 'helm version --short | grep -q "^v4\."'
check "kind"              kind --version
check "terraform"         terraform version
check "node >= 18"        bash -c '[[ "$(node -v | sed "s/^v//;s/\..*//")" -ge 18 ]]'
check "npm"               npm --version
check "git"               git --version
check "jq"                jq --version
check "python3 venv"      python3 -c 'import venv'
check "ansible (venv)"    bash -c "test -x '$ANSIBLE_VENV/bin/ansible-playbook'"
check "actionlint"        bash -c "command -v actionlint >/dev/null || test -x '$TOOLS_DIR/bin/actionlint'"
check "gt"                bash -c "command -v gt >/dev/null || test -x '$TOOLS_DIR/bin/gt'"
check "clúster responde"  kubectl cluster-info
check "nodos Ready"       bash -c '[[ "$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready")" -ge 3 ]]'
check "ingressClass traefik" bash -c 'for i in $(seq 1 30); do kubectl get ingressclass traefik >/dev/null 2>&1 && exit 0; sleep 2; done; exit 1'
check "2 agents"          bash -c '[[ "$(kubectl get nodes --no-headers | grep -vc control-plane)" -ge 2 ]]'

if [[ "$FAILS" -gt 0 ]]; then
  printf '\n%d verificación(es) fallaron. Revisá los mensajes de arriba.\n' "$FAILS" >&2
  exit 1
fi

cat <<EOF

=================================================================
ENTORNO LISTO
  usuario:    $DEVOPS_USER  (/home/$DEVOPS_USER)
  repo:       $REPO
  tools:      $TOOLS_DIR
  clúster:    $CLUSTER_NAME  (1 server + 2 agents, Traefik)
  ingress:    http://127.0.0.1:$INGRESS_PORT
  API:        https://127.0.0.1:$API_PORT
  kubeconfig: $KUBECONFIG_FILE

Abrí una sesión nueva (o 'source ~/.bashrc') para tener PATH y KUBECONFIG.
Después seguí con los módulos: $REPO/README.md
=================================================================
EOF
