#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 03: stash, recuperación de trabajo y git worktree
# Módulo: 01_git
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : sólo artefactos del ejercicio 03
#             - /tmp/lab-git-stash            (repo principal)
#             - /tmp/lab-git-stash/release-v1 (worktree creado con git worktree add)
#             - stash pendientes y metadatos de worktree dentro del repo
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/)
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-stash"
REPO="$LAB/taskflow-web"
WORKTREE="$LAB/release-v1"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

if [[ ! -e "$LAB" ]]; then
  echo "Nada que limpiar: $LAB no existe (ya limpio)."
  exit 0
fi

echo "OBJETOS A ELIMINAR (generados por este ejercicio)"
echo "  1) $LAB              tamaño: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
echo "  2) $WORKTREE  (worktree de la rama release/v1)"
find "$LAB" -maxdepth 2 | sed 's/^/     /'
echo

# 1) quitar el worktree correctamente antes de borrar su directorio
if [[ -e "$REPO/.git" ]]; then
  echo "Quitando worktrees..."
  git -C "$REPO" worktree remove --force "$WORKTREE" 2>/dev/null || true
  git -C "$REPO" worktree prune || true
  git -C "$REPO" stash clear 2>/dev/null || true
fi

# 2) borrar todo el escenario
echo "Eliminando $LAB ..."
rm -rf -- "$LAB"
echo "OK: limpieza completada (worktrees y repo)."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
