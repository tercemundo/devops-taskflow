#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 04: docker save/load/export/import
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - imágenes tf-lab-app:1.0 y tf-lab-rootfs:1.0
#   - contenedor temporal de export (si quedó alguno)
#   - /tmp/lab-docker-transfer (Dockerfile, *.tar, *.tar.gz)
# NO TOCA: los .sh/.md del curso ni ninguna otra imagen del host.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-transfer"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
for img in tf-lab-app:1.0 tf-lab-rootfs:1.0; do
  if docker image inspect "$img" >/dev/null 2>&1; then
    echo "  imagen: $img"
  else
    echo "  imagen: $img -> no existe (ya limpio)"
  fi
done
[[ -e "$LAB" ]] && { echo "  directorio: $LAB  ($(du -sh "$LAB" | cut -f1))"; find "$LAB" -maxdepth 2 | sed 's/^/    /'; } || echo "  $LAB -> no existe"
echo

docker ps -a --filter ancestor=tf-lab-app:1.0 --format '{{.Names}}' | while read -r c; do
  [[ -n "$c" ]] && docker rm -f "$c" >/dev/null || true
done
for img in tf-lab-app:1.0 tf-lab-rootfs:1.0; do
  docker image inspect "$img" >/dev/null 2>&1 && { echo "Eliminando imagen $img ..."; docker rmi "$img" >/dev/null; } || true
done
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otras imágenes del host."
