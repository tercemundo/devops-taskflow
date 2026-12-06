#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 04: cherry-pick, revert e integración selectiva
# Módulo: 01_git
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : sólo el escenario del ejercicio: /tmp/lab-git-cherry
#             (repo con las ramas fix/ranking, el cherry-pick y el revert)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de /tmp/lab-git-cherry
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-cherry"
REPO="$LAB/taskflow-ranking"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

if [[ ! -e "$LAB" ]]; then
  echo "Nada que limpiar: $LAB no existe (ya limpio)."
  exit 0
fi

echo "OBJETO A ELIMINAR (generado por este ejercicio)"
echo "  ruta     : $LAB"
echo "  repos    : $(find "$LAB" -maxdepth 2 -name .git -type d | wc -l) repositorio(s)"
echo "  tamaño   : $(du -sh "$LAB" 2>/dev/null | cut -f1)"
find "$LAB" -maxdepth 2 | sed 's/^/    /'
echo

if [[ -e "$REPO/.git" ]]; then
  git -C "$REPO" revert --abort 2>/dev/null || true
  git -C "$REPO" cherry-pick --abort 2>/dev/null || true
fi

echo "Eliminando $LAB ..."
rm -rf -- "$LAB"
echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
