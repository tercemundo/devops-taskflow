#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 05: roles, plantillas, facts e instalación de paquete con
#           become.
# Módulo: 07_infraascode
#
# Quita /tmp/lab-infra-ansible-roles si conserva la marca de este lab.
# DESINSTALA el paquete del SO (sl) SÓLO si la marca
# state/paquete-instalado-por-el-lab existe: eso significa que lo instaló
# este ejercicio. Si el paquete ya venía instalado antes del lab, se conserva.
# NO borra el venv compartido de Ansible, no toca el cluster k3d, el stack de
# Gitea ni el monitoring, y no desinstala ningún otro paquete.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-ansible-roles"
EXPECTED_LAB="/tmp/lab-infra-ansible-roles"
OWNER="05_lab_ansible_roles_plantillas_y_factos"
PKG="sl"
MARK="$LAB/state/paquete-instalado-por-el-lab"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] \
  || die "ruta inesperada, no se borra nada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

# --- 1. Desinstalar el paquete SÓLO si lo instaló el lab --------------------
desinstalado=0
if [[ -f "$MARK" ]]; then
  marca_contenido="$(cat "$MARK" 2>/dev/null || true)"
  if grep -Fq "$OWNER" <<<"$marca_contenido" && grep -Fq "$PKG" <<<"$marca_contenido"; then
    if command -v dpkg-query >/dev/null 2>&1 \
       && dpkg-query -W -f='${Status}' "$PKG" 2>/dev/null | grep -q 'install ok installed'; then
      echo "OBJETO DEL SISTEMA A DESINSTALAR (exclusivo de este ejercicio)"
      echo "  paquete:  $PKG ($(dpkg-query -W -f='${Version}' "$PKG" 2>/dev/null))"
      echo "  motivo:   instalado por $OWNER (marca $MARK)"
      echo "  riesgo:   sólo se retira $PKG; ningún otro paquete se toca"
      echo
      if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo -n apt-get remove -y --purge "$PKG" >/dev/null
        desinstalado=1
      else
        echo "AVISO: sudo no disponible sin contraseña; se omite la desinstalación."
        echo "       Desinstalalo manualmente: sudo apt-get remove --purge $PKG"
      fi
    fi
  else
    echo "AVISO: la marca no pertenece a este lab; el paquete NO se toca."
  fi
else
  echo "OK: no hay marca de instalación; el paquete $PKG (si existe) no se toca."
fi

# --- 2. Quitar el directorio local ------------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  echo
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: roles, plantillas, inventario y logs de las corridas"
  echo
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
fi

# --- 3. Verificación ---------------------------------------------------------
if [[ "$desinstalado" == "1" ]]; then
  if dpkg-query -W -f='${Status}' "$PKG" 2>/dev/null | grep -q 'install ok installed'; then
    die "$PKG sigue instalado tras la desinstalación"
  fi
  echo "OK: paquete $PKG desinstalado (él sólo lo había instalado este lab)."
else
  echo "OK: paquete $PKG sin cambios."
fi

echo "OK: limpieza completada."
echo "NO se borró el venv de Ansible (herramienta compartida de todos los labs)."
echo "NO se modificó el cluster k3d, el stack de Gitea ni el monitoring."
