#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 02: rescate con reflog + hook pre-commit
# Módulo: 01_git
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : sólo el escenario del ejercicio: /tmp/lab-git-reflog
#             (repo de prueba, hook pre-commit local, .env de pruebas)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de /tmp/lab-git-reflog
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-reflog"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

if [[ ! -e "$LAB" ]]; then
  echo "Nada que limpiar: $LAB no existe (ya limpio)."
  exit 0
fi

echo "OBJETO A ELIMINAR (generado por este ejercicio)"
echo "  ruta   : $LAB"
echo "  tamaño : $(du -sh "$LAB" 2>/dev/null | cut -f1)"
echo "  tipo   : repo git de prueba con hook pre-commit local"
find "$LAB" -maxdepth 2 | sed 's/^/    /'
echo

echo "Eliminando $LAB ..."
rm -rf -- "$LAB"
echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
