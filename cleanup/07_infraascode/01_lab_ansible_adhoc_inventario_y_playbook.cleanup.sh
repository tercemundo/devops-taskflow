#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01: inventario, comandos ad-hoc, playbook e idempotencia
# Módulo: 07_infraascode
#
# Quita sólo /tmp/lab-infra-ansible si conserva la marca de este lab.
# NO borra el venv compartido de Ansible, no toca el cluster k3d, el stack de
# Gitea, el monitoring ni ningún archivo fuera del escenario del ejercicio.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-ansible"
EXPECTED_LAB="/tmp/lab-infra-ansible"
OWNER="01_lab_ansible_adhoc_inventario_y_playbook"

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
  echo "No se borró el venv de Ansible ni se tocó el cluster k3d o el stack de Gitea."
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

# Verificación adicional: el escenario debe estar bajo /tmp y no puede ser /.
case "$LAB" in
  /tmp/lab-infra-ansible) ;;
  *) echo "ERROR: ruta fuera del patrón esperado; se preserva: $LAB" >&2; exit 1 ;;
esac

echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
echo "  incluye: inventario, playbook, artefactos del run y state/ de respuestas"
echo

rm -rf -- "$LAB"

echo "OK: limpieza local completada."
echo "NO se borró /home/devops/devops-taskflow-tools/venvs/ansible (herramienta compartida)."
echo "NO se modificó el cluster k3d, el stack de Gitea ni el monitoring."
