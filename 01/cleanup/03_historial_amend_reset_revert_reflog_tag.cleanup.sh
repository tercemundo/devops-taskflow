#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 03: amend, restore, reset, revert, reflog y tags
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 03 · Historial y rescate
#
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : /tmp/lab-git-03-historial/repo   (repo de práctica)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de las rutas listadas arriba.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-03-historial"
REPO="$LAB/repo"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if [[ -e "$REPO" ]]; then
  echo "  1) $REPO"
  echo "       tamaño: $(du -sh "$REPO" 2>/dev/null | cut -f1)"
  echo "       tipo  : repo git de práctica (ramas practica-* y tag v1.0.0 incluidos)"
  echo "       HEAD  : $(git -C "$REPO" symbolic-ref --short HEAD 2>/dev/null || echo 'desconocido')"
  echo "       ramas : $(git -C "$REPO" branch --format='%(refname:short)' 2>/dev/null | tr '\n' ' ')"
else
  echo "  1) $REPO  -> no existe (ya limpio)"
fi
echo

# --- abortar operaciones a medias antes de borrar ---
if [[ -e "$REPO/.git" ]]; then
  echo "Abortando merge/rebase/cherry-pick pendientes, si los hay..."
  git -C "$REPO" merge --abort 2>/dev/null || true
  git -C "$REPO" rebase --abort 2>/dev/null || true
  git -C "$REPO" cherry-pick --abort 2>/dev/null || true
  git -C "$REPO" bisect reset 2>/dev/null || true
fi

if [[ -e "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
