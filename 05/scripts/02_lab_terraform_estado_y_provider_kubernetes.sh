#!/usr/bin/env bash
# ============================================================================
# LAB 02 — Terraform: estado, provider de Kubernetes y ciclo init/validate/plan
# Genera archivos exclusivamente en /tmp/lab-infra-tf-estado.
# Instala Terraform sólo si falta (con verificación SHA256 de HashiCorp).
# NUNCA ejecuta apply: no crea, modifica ni borra nada del cluster k3d.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-estado"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-estado"
OWNER="02_lab_terraform_estado_y_provider_kubernetes"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
TF_BIN="$TOOLS_DIR/bin/terraform"
TF_VERSION="${TF_VERSION:-1.17.3}"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- Toolchain: Terraform sólo si falta -------------------------------------
step "Verificar toolchain de Terraform (se instala sólo si falta)"
if [[ -x "$TF_BIN" ]] && "$TF_BIN" version >/dev/null 2>&1; then
  printf '  %s\n' "$("$TF_BIN" version | head -1)"
else
  command -v curl >/dev/null 2>&1 || die "falta curl para descargar Terraform"
  command -v python3 >/dev/null 2>&1 || die "falta python3 para verificar el checksum"
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf -- '$tmp'" EXIT
  zip="$tmp/terraform.zip"
  sums="$tmp/SHA256SUMS"
  name="terraform_${TF_VERSION}_linux_amd64.zip"

  echo "  descargando terraform ${TF_VERSION} desde releases.hashicorp.com"
  curl -fsS -o "$zip" "https://releases.hashicorp.com/terraform/${TF_VERSION}/${name}"
  curl -fsS -o "$sums" "https://releases.hashicorp.com/terraform/${TF_VERSION}/terraform_${TF_VERSION}_SHA256SUMS"

  python3 - "$zip" "$sums" "$name" <<'PY'
import hashlib
import sys
from pathlib import Path

zip_path = Path(sys.argv[1])
sums_path = Path(sys.argv[2])
name = sys.argv[3]
expected = None
for line in sums_path.read_text(encoding="utf-8").splitlines():
    digest, filename = line.split(None, 1)
    if filename.strip() == name:
        expected = digest
if not expected:
    raise SystemExit("el archivo no figuraba en SHA256SUMS")
real = hashlib.sha256(zip_path.read_bytes()).hexdigest()
if real != expected:
    raise SystemExit("checksum distinto: esperado %s, obtenido %s" % (expected, real))
print("  checksum SHA256 verificado contra SHA256SUMS de HashiCorp")
PY

  python3 - "$zip" "$TF_BIN" <<'PY'
import sys
import zipfile
from pathlib import Path

archive, dest = Path(sys.argv[1]), Path(sys.argv[2])
with zipfile.ZipFile(archive) as handle:
    handle.extractall(dest.parent)
dest.chmod(0o755)
print("  instalado: %s" % dest)
PY
  "$TF_BIN" version | head -1
fi
[[ -x "$TF_BIN" ]] || die "no se pudo preparar $TF_BIN"

# --- Dependencia del cluster: el namespace "monitoring" ----------------------
# Estos labs leen "monitoring" como ejemplo de recurso que YA existe (data
# source): el ejercicio es observar cómo el plan lo lee sin proponer cambios.
# En el curso lo crea el módulo 09 (observabilidad), que va al final, y este
# lab es anterior: sin ese namespace el data source falla y no queda nada que
# leer. Se asegura acá, de forma idempotente: si ya existe no se toca, y
# ningún cleanup de este módulo lo borra.
step "Asegurar el namespace monitoring (lo LEE el data source)"
if ! command -v kubectl >/dev/null 2>&1; then
  printf '    aviso: falta kubectl; no se puede preparar monitoring (el plan fallará)\n' >&2
elif kubectl get namespace monitoring >/dev/null 2>&1; then
  echo "    ya existe: monitoring (se deja intacto)"
else
  kubectl create namespace monitoring >/dev/null 2>&1 \
    || die "no se pudo crear el namespace monitoring"
  echo "    creado: monitoring"
fi

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 022
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{iac,state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > iac/versions.tf
terraform {
  # Este lab sólo lee y planifica: jamás se ejecuta apply.
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}
EOF

cat <<'EOF' > iac/variables.tf
variable "kubeconfig" {
  description = "Ruta al kubeconfig del cluster local k3d tf-lab (sólo lectura)."
  type        = string
}

variable "namespace_pendiente" {
  description = "Namespace que este lab sólo PLANIFICA; no se aplica nunca."
  type        = string
  default     = "taskflow-tf-estado"
}

variable "namespace_existente" {
  description = "Namespace ya existente que se lee con un data source, sin modificarlo."
  type        = string
  default     = "monitoring"
}

variable "owner" {
  description = "Marca de propiedad del ejercicio, aplicada como label."
  type        = string
  default     = "02_lab_terraform_estado_y_provider_kubernetes"
}
EOF

cat <<'EOF' > iac/main.tf
provider "kubernetes" {
  # El provider sólo necesita la ruta del kubeconfig: no hay tokens en el código.
  config_path = var.kubeconfig
}

# Recurso PENDIENTE. El plan informa "1 to add", pero este lab no aplica:
# no existe ningún terraform.tfstate con este recurso.
# En el provider 3.x el tipo vigente es kubernetes_namespace_v1; el nombre
# anterior sigue existiendo pero está deprecado.
resource "kubernetes_namespace_v1" "pendiente" {
  metadata {
    name = var.namespace_pendiente

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "taskflow.lab/owner"           = var.owner
    }
  }
}

# Lectura de un namespace que YA existe. Un data source consulta el cluster
# durante el plan y jamás escribe: el plan no propone cambios sobre él.
data "kubernetes_namespace_v1" "existente" {
  metadata {
    name = var.namespace_existente
  }
}
EOF

cat <<'EOF' > iac/outputs.tf
output "namespace_que_se_planifica" {
  description = "Nombre del namespace que aparecería en el plan."
  value       = var.namespace_pendiente
}

output "namespace_leido_sin_cambios" {
  description = "Namespace existente leído por el data source."
  value       = try(data.kubernetes_namespace_v1.existente.metadata[0].name, null)
}
EOF

cat <<'EOF' > iac/terraform.tfvars
# Ruta local del kubeconfig del cluster k3d tf-lab. Sin credenciales embebidas.
kubeconfig = "/home/devops/devops-taskflow-tools/kubeconfig"
EOF

cat <<'EOF' > iac/.gitignore
.terraform/
.terraform.lock.hcl
*.tfstate
*.tfstate.backup
tfplan
EOF

cat <<'EOF' > state/.gitkeep
EOF

cat <<EOF
================================================================
ESCENARIO TERRAFORM LISTO EN: $WORK_DIR/iac
CONSIGNA (estado, provider y plan; SIN apply, sin tocar el cluster):
1. Mirá iac/versions.tf (provider kubernetes ~> 3.0), iac/main.tf (recurso
   pendiente + data source de lectura) y iac/terraform.tfvars (kubeconfig).
2. Inicializar y validar:
   $TF_BIN -chdir=$WORK_DIR/iac init
   $TF_BIN -chdir=$WORK_DIR/iac validate
3. Planificar (informa "1 to add"; NO hay apply en este lab):
   $TF_BIN -chdir=$WORK_DIR/iac plan
4. Estado: no debe existir terraform.tfstate, porque nada se aplicó.
5. Validación completa con respuestas:
   REQUIRE_TERRAFORM=1 bash 05/soluciones/02_lab_terraform_estado_y_provider_kubernetes.answers.sh
6. Ojo con el estado: terraform.tfstate es el mapa de lo desplegado. Nunca lo
   edites a mano, no lo subas al repo y no lo borres sin entender el impacto.
7. El provider sólo lee el kubeconfig: no hay tokens, usuarios ni contraseñas
   en los .tf de este ejercicio.
NO se ejecutó apply; no se creó, modificó ni eliminó ningún namespace.
================================================================
EOF
