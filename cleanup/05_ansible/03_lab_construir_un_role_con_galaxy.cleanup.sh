#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 03: 03_lab_construir_un_role_con_galaxy
# Módulo: 05_ansible
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - /tmp/lab-ansible-role (roles/tf_web completo, site*.yml, inventory.yml y salida/index.html)
# NO TOCA: el venv compartido /tmp/opencode/venv-ansible (toolchain de todos
# los labs), otros escenarios de Ansible ni los .sh/.md del curso.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-ansible-role"

case "$LAB" in
  /tmp/lab-ansible-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

if [[ ! -e "$LAB" ]]; then
  echo "Nada que limpiar: $LAB no existe (ya limpio)."
  exit 0
fi

echo "OBJETO A ELIMINAR (generado por este ejercicio)"
echo "  ruta   : $LAB"
echo "  tamaño : $(du -sh "$LAB" 2>/dev/null | cut -f1)"
find "$LAB" -maxdepth 2 | sed 's/^/    /'
echo

echo "Eliminando $LAB ..."
rm -rf -- "$LAB"
echo "OK: limpieza completada."
echo "NO se tocaron: el venv compartido, otros labs ni el material del curso."
