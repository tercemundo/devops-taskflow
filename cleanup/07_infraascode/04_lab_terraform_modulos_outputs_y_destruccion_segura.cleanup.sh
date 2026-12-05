#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 04: módulos, outputs, plan -destroy, import y destrucción
# Módulo: 07_infraascode
#
# DESTRUCCIÓN DE UN OBJETO REAL DEL CLUSTER: exige confirmación explícita
# con TERRAFORM_CLEANUP_CONFIRM=taskflow-infra.
#
# Destruye ÚNICAMENTE el namespace taskflow-tf-mod-uno (creado por el módulo
# de este lab) vía terraform destroy y luego borra /tmp/lab-infra-tf-modulos.
# NO borra el binario de Terraform, el plugin cache, el kubeconfig ni ningún
# otro namespace (monitoring, taskflow-* y el resto se conservan).
# NO borra el cluster k3d tf-lab ni el stack de Gitea.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-tf-modulos"
EXPECTED_LAB="/tmp/lab-infra-tf-modulos"
OWNER="04_lab_terraform_modulos_outputs_y_destruccion_segura"
NS_LAB="taskflow-tf-mod-uno"
CONFIRM_TOKEN="taskflow-infra"
TF_BIN="/home/devops/devops-taskflow-tools/bin/terraform"
KUBECONFIG_FILE="${KUBECONFIG:-/home/devops/devops-taskflow-tools/kubeconfig}"

die() { echo "ERROR: $*" >&2; exit 1; }

# kubectl y terraform viven en el toolchain compartido.
export PATH="/home/devops/devops-taskflow-tools/bin:$PATH"

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] \
  || die "ruta inesperada, no se borra nada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

if [[ "${TERRAFORM_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo "OPERACIÓN DESTRUCTIVA: este lab creó un namespace real en el cluster."
  echo
  echo "Objeto:   namespace $NS_LAB"
  echo "Cluster:  k3d tf-lab (contexto k3d-tf-lab)"
  echo "Estado:   $(kubectl get namespace "$NS_LAB" -o jsonpath='{.status.phase}' 2>/dev/null || echo 'no encontrado')"
  echo "Motivo:   este ejercicio lo creó con el módulo y hay que retirarlo."
  echo "Riesgo:   se elimina sólo ese namespace; no se toca ningún otro."
  echo
  echo "Para confirmar, re-ejecutá:"
  echo "  TERRAFORM_CLEANUP_CONFIRM=$CONFIRM_TOKEN \\"
  echo "    bash cleanup/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.cleanup.sh"
  exit 2
fi

echo "Confirmación recibida: se elimina ÚNICAMENTE el namespace $NS_LAB."

# --- 1. Destruir el namespace vía Terraform --------------------------------
if [[ -d "$LAB/iac" && -x "$TF_BIN" && -f "$LAB/iac/terraform.tfstate" ]]; then
  export KUBECONFIG="$KUBECONFIG_FILE"
  export TF_PLUGIN_CACHE_DIR="${TF_PLUGIN_CACHE:-/home/devops/devops-taskflow-tools/terraform-plugin-cache}"
  cd "$LAB/iac"
  if "$TF_BIN" state list 2>/dev/null | grep -q 'module.namespace_lab.kubernetes_namespace_v1.this\[0\]'; then
    echo "==> terraform destroy del namespace del módulo"
    "$TF_BIN" destroy -auto-approve -input=false -no-color \
      || die "terraform destroy falló (revisá el estado con: terraform state list)"
  else
    echo "==> El namespace no está en el estado de Terraform"
  fi
fi

# --- 2. Verificación de que desapareció ------------------------------------
if command -v kubectl >/dev/null 2>&1; then
  export KUBECONFIG="$KUBECONFIG_FILE"
  if kubectl get namespace "$NS_LAB" >/dev/null 2>&1; then
    die "el namespace $NS_LAB sigue existiendo tras el destroy"
  fi
  echo "OK: namespace $NS_LAB eliminado del cluster."
  echo "     monitoring y los namespaces taskflow-* siguen intactos."
fi

# --- 3. Quitar el directorio local ------------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -f "$LAB/.taskflow-lab-owner" ]] \
    || die "$LAB no tiene la guarda de propiedad; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner")" == "$OWNER" ]] \
    || die "la marca de propiedad no coincide; se preserva $LAB"
  echo
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: módulo, archivos .tf, .terraform/ y state/ con logs"
  echo
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe; no hay recursos locales que limpiar."
fi

echo "OK: limpieza completada."
echo "NO se borró terraform, el plugin cache ni el kubeconfig."
echo "NO se modificó el cluster k3d ni ningún otro namespace; el stack de Gitea y"
echo "el monitoring quedan intactos."
