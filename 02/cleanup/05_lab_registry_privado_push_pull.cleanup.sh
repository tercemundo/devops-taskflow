#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 05: registry privado + push/pull
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - contenedores tf-lab-api-run y tf-lab-registry
#   - volumen tf-lab-registry-data (con las imágenes subidas al registry)
#   - imágenes tf-lab-api:1.0 y localhost:5000/tf-lab-api:v1
#   - /tmp/lab-docker-registry (Dockerfile, server.py)
# NO TOCA: los .sh/.md del curso, la imagen base registry:2 ni otros recursos.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-registry"
VOL="tf-lab-registry-data"
REG="localhost:5000"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
for c in tf-lab-api-run tf-lab-registry; do
  if docker inspect "$c" >/dev/null 2>&1; then
    echo "  contenedor: $c  ($(docker inspect --format '{{.State.Status}}' "$c"))"
  else
    echo "  contenedor: $c -> no existe (ya limpio)"
  fi
done
docker volume inspect "$VOL" >/dev/null 2>&1 && echo "  volumen: $VOL" || echo "  volumen: $VOL -> no existe"
for img in tf-lab-api:1.0 "$REG/tf-lab-api:v1"; do
  docker image inspect "$img" >/dev/null 2>&1 && echo "  imagen: $img" || echo "  imagen: $img -> no existe"
done
[[ -e "$LAB" ]] && echo "  directorio: $LAB" || echo "  directorio: $LAB -> no existe"
echo

# 1) primero el contenedor de prueba y el registry (libera el puerto 5000)
for c in tf-lab-api-run tf-lab-registry; do
  docker inspect "$c" >/dev/null 2>&1 && { echo "Eliminando contenedor $c ..."; docker rm -f "$c" >/dev/null; } || true
done
# 2) imágenes del ejercicio
for img in tf-lab-api:1.0 "$REG/tf-lab-api:v1"; do
  docker image inspect "$img" >/dev/null 2>&1 && { echo "Eliminando imagen $img ..."; docker rmi "$img" >/dev/null; } || true
done
# 3) volumen con los datos del registry
docker volume inspect "$VOL" >/dev/null 2>&1 && { echo "Eliminando volumen $VOL ..."; docker volume rm "$VOL" >/dev/null; } || true
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada (puerto 5000 liberado)."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otros recursos del host."
