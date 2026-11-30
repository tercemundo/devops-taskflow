#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 01: conflicto en rebase + rebase interactivo
# Módulo: 01_git
#
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : todo lo generado por el setup/answers de ESTE ejercicio:
#              - /tmp/lab-git-taskflow            (repo de práctica)
#              - /tmp/.git-taskflow-drop-wip.sh   (editor auxiliar del answers)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de las rutas listadas arriba.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-taskflow"
EXTRA="/tmp/.git-taskflow-drop-wip.sh"     # creado por el answers.sh (fuera del lab)

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if [[ -e "$LAB" ]]; then
  echo "  1) $LAB"
  echo "       tamaño: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
  echo "       tipo  : repo git de prueba + editor auxiliar drop-wip.sh"
  find "$LAB" -maxdepth 2 | sed 's/^/         /'
else
  echo "  1) $LAB  -> no existe (ya limpio)"
fi
if [[ -e "$EXTRA" ]]; then
  echo "  2) $EXTRA  (editor secuencial de git rebase -i)"
fi
echo

# --- operaciones a medias antes de borrar ---
if [[ -e "$LAB/.git" ]]; then
  echo "Abortando un rebase pendiente (si lo hay)..."
  git -C "$LAB" rebase --abort 2>/dev/null || true
fi

if [[ -e "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi
if [[ -e "$EXTRA" ]]; then
  echo "Eliminando $EXTRA ..."
  rm -f -- "$EXTRA"
fi

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
