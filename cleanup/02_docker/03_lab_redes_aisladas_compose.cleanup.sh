#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 03: redes aisladas y healthchecks en Compose
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - proyecto Compose tf-lab-redes (contenedores db/api y sus 2 redes)
#   - /tmp/lab-docker-redes (compose.broken.yaml, compose.fixed.yaml)
# NO TOCA: los .sh/.md del curso, otros proyectos Compose ni redes ajenas.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-redes"
PROJECT="tf-lab-redes"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
docker ps -a --filter "name=${PROJECT}-" --format '  contenedor: {{.Names}}  {{.Status}}'
docker network ls --filter "name=${PROJECT}_" --format '  red: {{.Name}}'
[[ -e "$LAB" ]] && { echo "  directorio: $LAB"; find "$LAB" -maxdepth 1 | sed 's/^/    /'; } || echo "  $LAB -> no existe"
echo

# 1) bajar el proyecto Compose con sus redes (down = contenedores + redes)
if [[ -f "$LAB/compose.fixed.yaml" ]]; then
  echo "docker compose down (contenedores + redes del proyecto)..."
  docker compose -f "$LAB/compose.fixed.yaml" -p "$PROJECT" down -v --remove-orphans || true
fi
# 2) por si quedó algo suelto del proyecto
docker ps -a --filter "name=${PROJECT}-" --format '{{.Names}}' | while read -r c; do
  [[ -n "$c" ]] && docker rm -f "$c" >/dev/null || true
done
for net in "${PROJECT}_backend-net" "${PROJECT}_frontend-net"; do
  docker network inspect "$net" >/dev/null 2>&1 && { echo "Eliminando red $net ..."; docker network rm "$net" >/dev/null; } || true
done
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otros proyectos/redes."
