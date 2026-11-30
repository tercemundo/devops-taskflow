#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 07: ARG/ENV, LABEL y caché
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - imágenes tf-lab-build:base, tf-lab-build:1.2.3, tf-lab-build:nocache
#   - logs de build /tmp/tf-build1.log y /tmp/tf-build4.log (del answers.sh)
#   - /tmp/lab-docker-buildargs (Dockerfile, greeting.py, requirements.txt)
# NO TOCA: los .sh/.md del curso ni otras imágenes del host.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-buildargs"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
docker images --filter=reference='tf-lab-build' --format '  imagen: {{.Repository}}:{{.Tag}}  {{.Size}}'
for f in /tmp/tf-build1.log /tmp/tf-build4.log; do
  [[ -e "$f" ]] && echo "  log: $f" || true
done
[[ -e "$LAB" ]] && echo "  directorio: $LAB" || echo "  $LAB -> no existe"
echo

# sólo imágenes del ejercicio, por referencia exacta tf-lab-build:*
docker images --filter=reference='tf-lab-build' --format '{{.Repository}}:{{.Tag}}' | while read -r img; do
  [[ -n "$img" ]] && { echo "Eliminando imagen $img ..."; docker rmi "$img" >/dev/null 2>&1 || true; }
done
rm -f -- /tmp/tf-build1.log /tmp/tf-build4.log
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otras imágenes del host."
