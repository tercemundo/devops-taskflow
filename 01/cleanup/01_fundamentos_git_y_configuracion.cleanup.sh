#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 01: fundamentos de Git y configuración
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 01 · Fundamentos
#
# POLÍTICA DE ESTE CLEANUP
#   BORRA  : /tmp/lab-git-01-fundamentos
#              - home/     HOME aislado del ejercicio (incluye su .gitconfig)
#              - equipo/   repositorio de práctica
#   NO TOCA: el ~/.gitconfig real (el ejercicio corre con HOME propio),
#            ni los .sh ni los .md del curso (scripts/, soluciones/, cleanup/),
#            ni ningún archivo fuera de las rutas listadas arriba.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-git-01-fundamentos"

case "$LAB" in
  /tmp/lab-git-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if [[ -e "$LAB" ]]; then
  echo "  1) $LAB"
  echo "       tamaño: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
  echo "       tipo  : HOME aislado del lab + repositorio de práctica"
  find "$LAB" -maxdepth 2 | sed 's/^/         /'
else
  echo "  1) $LAB  -> no existe (ya limpio)"
fi
echo

if [[ -e "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza completada."
echo "NO se tocó: ~/.gitconfig real, ni scripts/, soluciones/, cleanup/."
