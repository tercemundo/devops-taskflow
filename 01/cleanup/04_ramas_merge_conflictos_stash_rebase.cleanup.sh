#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 04: ramas, merge, conflictos, stash y rebase
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 04 · Flujo paralelo
#
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : /tmp/lab-git-04-ramas/repo   (repo de práctica con todas sus ramas)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de las rutas listadas arriba.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-04-ramas"
REPO="$LAB/repo"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if [[ -e "$REPO" ]]; then
  echo "  1) $REPO"
  echo "       tamaño: $(du -sh "$REPO" 2>/dev/null | cut -f1)"
  echo "       tipo  : repo git de práctica"
  echo "       HEAD  : $(git -C "$REPO" symbolic-ref --short HEAD 2>/dev/null || echo 'desconocido')"
  echo "       ramas : $(git -C "$REPO" branch --format='%(refname:short)' 2>/dev/null | tr '\n' ' ')"
  echo "       stash : $(git -C "$REPO" stash list 2>/dev/null | wc -l) entrada(s)"
else
  echo "  1) $REPO  -> no existe (ya limpio)"
fi
echo

if [[ -e "$REPO/.git" ]]; then
  echo "Abortando merge/rebase/cherry-pick pendientes, si los hay..."
  git -C "$REPO" merge --abort 2>/dev/null || true
  git -C "$REPO" rebase --abort 2>/dev/null || true
  git -C "$REPO" cherry-pick --abort 2>/dev/null || true
fi

if [[ -e "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
