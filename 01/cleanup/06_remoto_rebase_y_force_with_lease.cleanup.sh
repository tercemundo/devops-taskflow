#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 06: remote, tracking, rebase y force-with-lease
# Módulo: 01_git
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : sólo el escenario del ejercicio 06, TODO local (no toca GitHub):
#             - /tmp/lab-git-remote/project.git (repo bare que hacía de origin)
#             - /tmp/lab-git-remote/devA         (clone del desarrollador A)
#             - /tmp/lab-git-remote/devB         (clone del desarrollador B)
#             - rebase/merge/cherry-pick pendientes en los clones
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de /tmp/lab-git-remote
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-remote"
REMOTE="$LAB/project.git"
DEV_A="$LAB/devA"
DEV_B="$LAB/devB"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

if [[ ! -e "$LAB" ]]; then
  echo "Nada que limpiar: $LAB no existe (ya limpio)."
  exit 0
fi

echo "OBJETOS A ELIMINAR (generados por este ejercicio)"
echo "  1) $REMOTE   (repo bare local)"
echo "  2) $DEV_A"
echo "  3) $DEV_B"
echo "  tamaño total: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
find "$LAB" -maxdepth 2 | sed 's/^/    /'
echo

# 1) abortar operaciones a medias en cada clone
for d in "$DEV_A" "$DEV_B"; do
  if [[ -e "$d/.git" ]]; then
    git -C "$d" rebase --abort 2>/dev/null || true
    git -C "$d" merge --abort 2>/dev/null || true
    git -C "$d" cherry-pick --abort 2>/dev/null || true
  fi
done

# 2) borrar remoto, clones y todo el escenario
echo "Eliminando $LAB ..."
rm -rf -- "$LAB"
echo "OK: limpieza completada (remoto bare + 2 clones, todo local)."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
