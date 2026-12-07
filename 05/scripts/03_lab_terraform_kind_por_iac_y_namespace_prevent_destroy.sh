#!/usr/bin/env bash
# ============================================================================
# LAB 03 — Terraform: cluster por IaC (sólo plan), namespace con
#           prevent_destroy = true y reuso de namespaces existentes.
# Genera archivos exclusivamente en /tmp/lab-infra-tf-namespace.
# Instala Terraform sólo si falta (SHA256 verificado).
# El apply de este lab crea UN namespace nuevo; nunca borra ni modifica los
# namespaces que ya existen (monitoring, taskflow-*, etc.).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-namespace"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-namespace"
OWNER="03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy"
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

# --- Dependencia del cluster: los namespaces reutilizados -------------------
# Este lab reusa namespaces que YA existen, en vez de crearlos: ese es el
# punto del ejercicio (data source + for_each, sin gestión de Terraform).
# "monitoring" lo crea el módulo 09 (observabilidad), que va al final del
# curso; "taskflow-lab" lo usa el módulo 03 pero su cleanup lo borra. Se
# aseguran acá, idempotente: si existen no se tocan, y ningún cleanup de este
# módulo los borra.
step "Asegurar los namespaces reutilizados (los LEE el data source)"
if ! command -v kubectl >/dev/null 2>&1; then
  printf '    aviso: falta kubectl; no se pueden preparar (el plan fallará)\n' >&2
else
  for ns in monitoring taskflow-lab; do
    if kubectl get namespace "$ns" >/dev/null 2>&1; then
      echo "    ya existe: $ns (se deja intacto)"
    else
      kubectl create namespace "$ns" >/dev/null 2>&1 \
        || die "no se pudo crear el namespace $ns"
      echo "    creado: $ns"
    fi
  done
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
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }
}
EOF

cat <<'EOF' > iac/variables.tf
variable "kubeconfig" {
  description = "Ruta al kubeconfig del cluster local k3d tf-lab."
  type        = string
}

variable "crear_cluster" {
  description = <<-EOT
    false (defecto): sólo se PLANIFICA cómo se habría creado el cluster por IaC.
    true: ejecutaría el local-exec que crea el cluster. Nunca se usa en este lab:
    el cluster tf-lab ya existe y no se toca.
  EOT
  type        = bool
  default     = false
}

variable "nombre_cluster" {
  description = "Nombre del cluster que se crearía por IaC."
  type        = string
  default     = "tf-lab"
}

variable "namespace_lab" {
  description = "Namespace NUEVO que sí se crea, protegido con prevent_destroy."
  type        = string
  default     = "taskflow-iac-lab"
}

variable "namespaces_reutilizados" {
  description = "Namespaces ya existentes que sólo se LEE, sin gestionarlos."
  type        = list(string)
  default     = ["monitoring", "taskflow-lab"]
}

variable "owner" {
  description = "Marca de propiedad del ejercicio, aplicada como label."
  type        = string
  default     = "03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy"
}
EOF

cat <<'EOF' > iac/provider.tf
provider "kubernetes" {
  # Sólo la ruta del kubeconfig: sin tokens, usuarios ni contraseñas.
  config_path = var.kubeconfig
}
EOF

cat <<'EOF' > iac/cluster.tf
# ---------------------------------------------------------------------------
# CÓMO SE HABRÍA CREADO EL CLUSTER POR IaC
# Este archivo es una DEMOSTRACIÓN: crear_cluster = false (defecto), así que
# el plan informa "0 to add" para este recurso y jamás se ejecuta.
# El cluster tf-lab existente NO se recrea, no se borra y no se modifica.
# ---------------------------------------------------------------------------
resource "null_resource" "cluster_k3d" {
  count = var.crear_cluster ? 1 : 0

  # Comando real que habría corrido el IaC para levantar el cluster.
  # Se muestra el equivalente a kind por si se usa ese binario.
  provisioner "local-exec" {
    command = <<-EOT
      set -euo pipefail
      # Equivalente con k3d (lo que usa este laboratorio):
      k3d cluster create ${var.nombre_cluster} --agents 2 --wait
      # Equivalente con kind (binario oficial de Kubernetes):
      #   kind create cluster --name ${var.nombre_cluster} --wait 120s
    EOT
  }
}

# Variante con el provider de kind (sólo referida, no se inicializa para no
# descargar providers que este lab no usa):
#
#   terraform {
#     required_providers {
#       kind = { source = "tehcy/kind", version = "~> 0.6" }
#     }
#   }
#
#   resource "kind_cluster" "lab" {
#     name           = var.nombre_cluster
#     wait_for_ready = true
#   }
EOF

cat <<'EOF' > iac/namespace.tf
# Namespace NUEVO de este lab. Es el único recurso que se aplica.
#
# prevent_destroy es una directiva de lifecycle y debe ser un booleano LITERAL:
# no admite variables ni expresiones. Si alguien intenta destruirlo con
# `terraform destroy`, Terraform se niega y el namespace queda en pie.
resource "kubernetes_namespace_v1" "lab" {
  metadata {
    name = var.namespace_lab

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "taskflow.lab/owner"           = var.owner
      "taskflow.lab/protected"       = "true"
    }

    annotations = {
      "taskflow.lab/created-by" = "terraform-prevent-destroy-demo"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}
EOF

cat <<'EOF' > iac/reuse.tf
# REUSO DE NAMESPACES EXISTENTES
#
# Un data source LEE un objeto que ya existe. Terraform lo consulta durante el
# plan y no propone cambios: no lo crea, no lo modifica y no lo borra. Es la
# forma declarativa de consumir infraestructura ajena sin apropiarse de ella.
#
# Con for_each reusamos varios a la vez desde una lista de variables.
data "kubernetes_namespace_v1" "reutilizados" {
  for_each = toset(var.namespaces_reutilizados)

  metadata {
    name = each.value
  }
}
EOF

cat <<'EOF' > iac/outputs.tf
output "namespace_creado" {
  description = "Namespace nuevo creado por este lab y protegido por prevent_destroy."
  value       = kubernetes_namespace_v1.lab.metadata[0].name
}

output "namespaces_reutilizados" {
  description = "Namespaces existentes leídos, sin gestión ni cambios."
  value = {
    for name, ns in data.kubernetes_namespace_v1.reutilizados :
    name => ns.metadata[0].name
  }
}

output "cluster_creado_por_iac" {
  description = "true si el lab intentaría crear el cluster (no aplica en este ejercicio)."
  value       = var.crear_cluster
}
EOF

cat <<'EOF' > iac/terraform.tfvars
kubeconfig = "/home/devops/devops-taskflow-tools/kubeconfig"
# El cluster ya existe: el bloque de IaC queda sólo para planificar.
crear_cluster = false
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
CONSIGNA (cluster por IaC en plan, namespace protegido y reuso):
1. Mirá iac/cluster.tf: cómo se habría creado el cluster por IaC, con
   crear_cluster = false (NO se crea ni se borra el tf-lab existente).
2. Mirá iac/namespace.tf: lifecycle { prevent_destroy = true } (booleano literal).
3. Mirá iac/reuse.tf: data source + for_each sobre namespaces ya existentes.
4. Inicializar y planificar:
   $TF_BIN -chdir=$WORK_DIR/iac init
   $TF_BIN -chdir=$WORK_DIR/iac plan
   (esperado: "Plan: 1 to add" — sólo el namespace; el cluster no aparece)
5. Aplicar SÓLO el namespace de este lab:
   $TF_BIN -chdir=$WORK_DIR/iac apply -auto-approve
6. Intentar destruirlo: Terraform se debe NEGAR por prevent_destroy y el
   namespace debe seguir Active. No fuerces el borrado con kubectl.
7. Validación completa:
   bash 05/soluciones/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.answers.sh
8. Reuso: outputs.namespaces_reutilizados lista monitoring y taskflow-lab
   SIN gestionarlos. El estado del lab contiene un solo recurso.
9. La limpieza del namespace requiere confirmación explícita:
   TERRAFORM_CLEANUP_CONFIRM=taskflow-infra \\
     bash 05/cleanup/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.cleanup.sh
NO se borra ni se modifica ningún namespace preexistente ni el cluster.
================================================================
EOF
