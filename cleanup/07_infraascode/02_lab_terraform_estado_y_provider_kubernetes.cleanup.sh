#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02: estado, provider de Kubernetes y plan
# Módulo: 07_infraascode
#
# Quita sólo /tmp/lab-infra-tf-estado si conserva la marca de este lab.
# El lab nunca ejecutó apply: no hay namespace que destruir en el cluster.
# NO borra el binario de Terraform, el plugin cache, el kubeconfig ni nada
# del cluster k3d (monitoring, taskflow-* y el resto se conservan).
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-tf-estado"
EXPECTED_LAB="/tmp/lab-infra-tf-estado"
OWNER="02_lab_terraform_estado_y_provider_kubernetes"

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un directorio que sea enlace simbólico: $LAB" >&2
  exit 1
}

if [[ ! -e "$LAB" ]]; then
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
  echo "No hubo apply en este lab: no existe estado ni recursos en el cluster."
  exit 0
fi
[[ -d "$LAB" ]] || {
  echo "ERROR: $LAB no es un directorio; se preserva" >&2
  exit 1
}
[[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] || {
  echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se preserva" >&2
  exit 1
}
[[ ! -f "$LAB/iac/terraform.tfstate" ]] || {
  echo "ERROR: existe terraform.tfstate; este lab jamás debió aplicar nada." >&2
  echo "Se preserva el directorio para inspección manual: $LAB" >&2
  exit 1
}

echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
echo "  incluye: archivos .tf, .terraform/ del provider y state/ con logs del plan"
echo

rm -rf -- "$LAB"

echo "OK: limpieza local completada."
echo "NO se ejecutó terraform destroy ni apply: no había recursos gestionados."
echo "NO se borró terraform, el plugin cache ni el kubeconfig; el cluster k3d queda intacto."
