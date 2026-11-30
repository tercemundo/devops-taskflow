#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 02: multi-stage y non-root
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - contenedor temporal tf-lab-api-good
#   - imágenes taskflow-api:bad y taskflow-api:good
#   - /tmp/lab-docker-multistage (app.py, requirements.txt, Dockerfile.*)
# NO TOCA: los .sh/.md del curso ni ninguna otra imagen del host.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-multistage"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
docker ps -a --filter name=tf-lab-api-good --format '  contenedor: {{.Names}}  {{.Status}}'
for img in taskflow-api:bad taskflow-api:good; do
  if docker image inspect "$img" >/dev/null 2>&1; then
    echo "  imagen: $img  ($(docker image inspect "$img" --format '{{.Size}}' | awk '{printf "%.0f MB", $1/1024/1024}'))"
  else
    echo "  imagen: $img  -> no existe (ya limpio)"
  fi
done
[[ -e "$LAB" ]] && echo "  directorio: $LAB  ($(du -sh "$LAB" 2>/dev/null | cut -f1))" || echo "  $LAB -> no existe"
echo

docker rm -f tf-lab-api-good >/dev/null 2>&1 || true
for img in taskflow-api:bad taskflow-api:good; do
  docker image inspect "$img" >/dev/null 2>&1 && { echo "Eliminando imagen $img ..."; docker rmi "$img" >/dev/null; } || true
done
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otras imágenes del host."
