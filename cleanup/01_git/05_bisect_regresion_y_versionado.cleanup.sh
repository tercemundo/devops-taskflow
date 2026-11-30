#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 05: git bisect + versionado semver con tags
# Módulo: 01_git
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : sólo el escenario del ejercicio: /tmp/lab-git-bisect
#             (repo de pruebas, sesión de bisect si quedó activa y el tag v1.1.0,
#              todos artefactos del ejercicio)
#   NO TOCA: los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de /tmp/lab-git-bisect
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-bisect"
REPO="$LAB/taskflow-calc"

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
echo "  tamaño   : $(du -sh "$LAB" 2>/dev/null | cut -f1)"
find "$LAB" -maxdepth 2 | sed 's/^/    /'
echo

# 1) salir de una sesión de bisect si quedó activa
if [[ -e "$REPO/.git" ]]; then
  git -C "$REPO" bisect reset 2>/dev/null || true
fi

# 2) borrar todo el escenario (incluye el tag v1.1.0 creado por el answers)
echo "Eliminando $LAB ..."
rm -rf -- "$LAB"
echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ (los .sh y .md del curso)."
