#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 02: ciclo de vida, staging, diff y gitignore
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 02 · Ciclo local
#
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : /tmp/lab-git-02-ciclo-local
#              - mi-app-gitea/   el repo de práctica (incluye .env de mentira)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de las rutas listadas arriba.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-02-ciclo-local"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if [[ -e "$LAB" ]]; then
  echo "  1) $LAB"
  echo "       tamaño: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
  echo "       tipo  : repo git de práctica con .env ficticio, logs y node_modules"
  find "$LAB" -maxdepth 2 | sed 's/^/         /'
else
  echo "  1) $LAB  -> no existe (ya limpio)"
fi
echo

if [[ -e "$LAB/mi-app-gitea/.git" ]]; then
  echo "Abortando una operación a medias (merge/rebase), si la hay..."
  git -C "$LAB/mi-app-gitea" merge --abort 2>/dev/null || true
  git -C "$LAB/mi-app-gitea" rebase --abort 2>/dev/null || true
fi

if [[ -e "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
