#!/usr/bin/env bash
# ============================================================================
# LAB 04 — Terraform: módulos, outputs, plan -destroy como ensayo, import y
#           destrucción segura de lo que creó el lab.
# Genera archivos exclusivamente en /tmp/lab-infra-tf-modulos.
# Instala Terraform sólo si falta (SHA256 verificado).
# El apply crea namespaces NUEVOS del lab (taskflow-tf-mod-*); nunca toca los
# existentes (monitoring, taskflow-*, etc.).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-modulos"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-modulos"
OWNER="04_lab_terraform_modulos_outputs_y_destruccion_segura"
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
# El módulo reutilizable del lab se ejercita con dos instancias: una crea su
# namespace y otra reusa "monitoring" con create = false. Esa segunda sólo
# puede LEER un namespace que ya exista; en el curso lo crea el módulo 09
# (observabilidad), que va al final. Se asegura acá, idempotente: si existe no
# se toca, y el cleanup del lab no lo borra (sólo sale del estado).
step "Asegurar el namespace monitoring (lo LEE la instancia create = false)"
if ! command -v kubectl >/dev/null 2>&1; then
  printf '    aviso: falta kubectl; no se puede preparar monitoring (el apply fallará)\n' >&2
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
mkdir -p "$WORK_DIR"/{iac/modules/namespace,state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Módulo reutilizable ----------------------------------------------------
cat <<'EOF' > iac/modules/namespace/main.tf
# ---------------------------------------------------------------------------
# MÓDULO: crea (o reusa, con create = false) un namespace con labels.
# Un módulo encapsula configuración reutilizable: entrada = variables,
# salida = outputs. Aquí el mismo módulo se usa para dos namespaces distintos.
# ---------------------------------------------------------------------------
variable "name" {
  description = "Nombre del namespace a crear."
  type        = string
}

variable "labels" {
  description = "Labels del namespace."
  type        = map(string)
  default     = {}
}

variable "create" {
  description = "false: sólo se LEE el namespace existente, sin gestionarlo."
  type        = bool
  default     = true
}

# Recurso gestionado. Se crea sólo si create = true.
resource "kubernetes_namespace_v1" "this" {
  count = var.create ? 1 : 0

  metadata {
    name = var.name
    labels = merge(var.labels, {
      "app.kubernetes.io/managed-by" = "terraform"
    })
  }

  lifecycle {
    prevent_destroy = false
  }
}

# Cuando create = false, el módulo LEE un namespace que ya existe. Sólo
# consulta el cluster: no lo crea, no lo modifica y no lo borra.
data "kubernetes_namespace_v1" "existing" {
  count = var.create ? 0 : 1

  metadata {
    name = var.name
  }
}

output "name" {
  description = "Nombre del namespace (creado o reusado)."
  value       = var.create ? kubernetes_namespace_v1.this[0].metadata[0].name : data.kubernetes_namespace_v1.existing[0].metadata[0].name
}

output "created" {
  description = "true si este módulo creó el namespace; false si sólo lo reusó."
  value       = var.create
}
EOF

cat <<'EOF' > iac/modules/namespace/versions.tf
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}
EOF

# --- Raíz -------------------------------------------------------------------
cat <<'EOF' > iac/versions.tf
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}
EOF

cat <<'EOF' > iac/provider.tf
provider "kubernetes" {
  # Sólo la ruta del kubeconfig: sin tokens, usuarios ni contraseñas.
  config_path = var.kubeconfig
}
EOF

cat <<'EOF' > iac/variables.tf
variable "kubeconfig" {
  description = "Ruta al kubeconfig del cluster local k3d tf-lab."
  type        = string
}

variable "namespace_lab" {
  description = "Namespace NUEVO que crea este lab mediante el módulo."
  type        = string
  default     = "taskflow-tf-mod-uno"
}

variable "namespace_reusado" {
  description = "Namespace existente que el módulo sólo LEE (create = false)."
  type        = string
  default     = "monitoring"
}

variable "owner" {
  description = "Marca de propiedad del ejercicio, aplicada como label."
  type        = string
  default     = "04_lab_terraform_modulos_outputs_y_destruccion_segura"
}
EOF

cat <<'EOF' > iac/main.tf
# Instancia 1 del módulo: CREA el namespace propio del lab.
module "namespace_lab" {
  source = "./modules/namespace"

  name   = var.namespace_lab
  create = true

  labels = {
    "taskflow.lab/owner"    = var.owner
    "taskflow.lab/exercise" = "04-modulos"
  }
}

# Instancia 2 del módulo: REUSA un namespace que ya existe. create = false
# hace que el módulo sólo lo lea: no lo gestiona ni puede borrarlo.
module "namespace_reusado" {
  source = "./modules/namespace"

  name   = var.namespace_reusado
  create = false
}
EOF

cat <<'EOF' > iac/outputs.tf
output "namespace_creado" {
  description = "Namespace creado por el módulo para este lab."
  value       = module.namespace_lab.name
}

output "namespace_reusado" {
  description = "Namespace existente sólo leído por el módulo."
  value       = module.namespace_reusado.name
}

output "resumen" {
  description = "Resumen legible de lo que hace cada instancia del módulo."
  value = {
    creado    = "${module.namespace_lab.name} (created=${module.namespace_lab.created})"
    reusado   = "${module.namespace_reusado.name} (created=${module.namespace_reusado.created})"
  }
}
EOF

cat <<'EOF' > iac/terraform.tfvars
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
CONSIGNA (módulos, outputs, ensayo de destrucción e import):
1. Mirá iac/modules/namespace/ (módulo con create: crea o sólo lee) y
   iac/main.tf (dos instancias: una crea, otra reusa monitoring).
2. Inicializar y validar:
   $TF_BIN -chdir=$WORK_DIR/iac init
   $TF_BIN -chdir=$WORK_DIR/iac validate
3. Aplicar (crea SÓLO taskflow-tf-mod-uno):
   $TF_BIN -chdir=$WORK_DIR/iac apply -auto-approve
   $TF_BIN -chdir=$WORK_DIR/iac output
4. Ensayo de destrucción SIN ejecutarla:
   $TF_BIN -chdir=$WORK_DIR/iac plan -destroy
   (muestra qué se borraría; NO se ejecuta destroy todavía)
5. Validación completa con respuestas:
   bash 05/soluciones/04_lab_terraform_modulos_outputs_y_destruccion_segura.answers.sh
6. Destrucción real (sólo lo que creó el lab, con confirmación explícita):
   TERRAFORM_CLEANUP_CONFIRM=taskflow-infra \\
     bash 05/cleanup/04_lab_terraform_modulos_outputs_y_destruccion_segura.cleanup.sh
NO se borra ni se modifica ningún namespace preexistente ni el cluster.
================================================================
EOF
