#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01 (05_ansible): proyecto con roles, plantillas, facts y Vault
# Módulo: 05_ansible
#
# Quita /tmp/lab-ansible-taskflow si conserva la marca de este lab (incluye la
# contraseña local del vault, 0600, y las variables cifradas: mueren juntas) y
# el .env renderizado en /tmp/opt-taskflow-demo (contiene valores resueltos).
# NO borra el venv compartido de Ansible ni la colección community.general
# (herramientas compartidas), no toca el cluster k3d, el stack de Gitea ni el
# monitoring. Las tareas de hardening nunca se ejecutaron (connection=local).
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-ansible-taskflow"
EXPECTED_LAB="/tmp/lab-ansible-taskflow"
ENV_DIR="/tmp/opt-taskflow-demo"
EXPECTED_ENV_DIR="/tmp/opt-taskflow-demo"
OWNER="01_lab_generar_proyecto_ansible_debian"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] \
  || die "ruta inesperada, no se borra nada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

# --- 1. Quitar el .env renderizado (fuera del lab, con guarda de ruta) ------
if [[ -e "$ENV_DIR" ]]; then
  [[ "$ENV_DIR" == "$EXPECTED_ENV_DIR" && "$ENV_DIR" != "/" ]] \
    || die "ruta inesperada del .env, no se borra: $ENV_DIR"
  [[ -d "$ENV_DIR" ]] || die "$ENV_DIR no es un directorio; se preserva"
  echo "OBJETO LOCAL A ELIMINAR (salida del despliegue, exclusiva del lab)"
  echo "  directorio: $ENV_DIR ($(du -sh "$ENV_DIR" 2>/dev/null | cut -f1))"
  echo "  incluye: .env renderizado con valores resueltos de la plantilla"
  echo
  rm -rf -- "$ENV_DIR"
else
  echo "OK: $ENV_DIR no existe; no hay salida del despliegue que limpiar."
fi

# --- 2. Quitar el directorio del lab ---------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  echo
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: roles, plantilla, inventario, contraseña local del vault"
  echo "           (0600), variables cifradas y logs de las corridas"
  echo
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
fi

# --- 3. Verificación ---------------------------------------------------------
[[ ! -e "$LAB" ]] || die "$LAB sigue existiendo tras la limpieza"
[[ ! -e "$ENV_DIR" ]] || die "$ENV_DIR sigue existiendo tras la limpieza"

echo "OK: limpieza completada."
echo "NO se borró el venv de Ansible ni community.general (herramientas compartidas)."
echo "NO se modificó el cluster k3d, el stack de Gitea ni el monitoring."
