#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 06: Vault, block/rescue/always, idempotencia y lint
# Módulo: 07_infraascode
#
# Quita sólo /tmp/lab-infra-ansible-vault si conserva la marca de este lab.
# El directorio incluye la contraseña local del vault (.vault-password-file,
# 0600) y las variables cifradas: ambos mueren juntos.
# NO borra el venv compartido de Ansible, no toca el cluster k3d, el stack de
# Gitea ni el monitoring. No hubo become: no hay cambios en el sistema.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-ansible-vault"
EXPECTED_LAB="/tmp/lab-infra-ansible-vault"
OWNER="06_lab_ansible_vault_idempotencia_y_lint"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] \
  || die "ruta inesperada, no se borra nada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

if [[ ! -e "$LAB" ]]; then
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
  echo "No hubo become en este lab: no hay cambios en el sistema que revertir."
  exit 0
fi
[[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
[[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"

echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
echo "  incluye: playbook, variables cifradas, contraseña local del vault"
echo "           (0600) y logs de las corridas"
echo

rm -rf -- "$LAB"

echo "OK: limpieza local completada (contraseña del vault incluida)."
echo "NO se borró /home/devops/devops-taskflow-tools/venvs/ansible (herramienta compartida)."
echo "NO se modificó el cluster k3d, el stack de Gitea ni el monitoring."
