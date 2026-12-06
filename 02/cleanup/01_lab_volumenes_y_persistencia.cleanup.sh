#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 01: volúmenes y persistencia
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por el setup/answers de ESTE ejercicio
#   - contenedor db-vol-test
#   - volumen mariadb_taskflow_vol
#   - /tmp/lab-docker-volumenes (init.sql, backup/dump.sql)
# NO TOCA: los .sh/.md del curso, otros contenedores/volúmenes del host
# (hay proyectos en producción: artex, sigo, freellmapi...).
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-volumenes"
DB="db-vol-test"
VOL="mariadb_taskflow_vol"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if docker inspect "$DB" >/dev/null 2>&1; then
  echo "  1) contenedor $DB  ($(docker inspect --format '{{.State.Status}}' "$DB"))"
else
  echo "  1) contenedor $DB  -> no existe (ya limpio)"
fi
if docker volume inspect "$VOL" >/dev/null 2>&1; then
  echo "  2) volumen $VOL"
else
  echo "  2) volumen $VOL  -> no existe (ya limpio)"
fi
if [[ -e "$LAB" ]]; then
  echo "  3) $LAB  ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  3) $LAB  -> no existe (ya limpio)"
fi
echo

docker inspect "$DB" >/dev/null 2>&1 && { echo "Eliminando contenedor $DB ..."; docker rm -f "$DB" >/dev/null; } || true
docker volume inspect "$VOL" >/dev/null 2>&1 && { echo "Eliminando volumen $VOL ..."; docker volume rm "$VOL" >/dev/null; } || true
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otros recursos Docker del host."
