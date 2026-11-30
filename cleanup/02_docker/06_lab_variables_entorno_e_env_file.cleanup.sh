#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 06: variables de entorno -e / --env-file
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - contenedores temporales tf-lab-env-check / tf-lab-inspect
#   - proyecto Compose de ejemplo (compose.env.example.yaml), si quedó algo
#   - imagen tf-lab-env:1.0
#   - /tmp/lab-docker-env (app/, app.env, .env, compose.env.example.yaml)
# NO TOCA: los .sh/.md del curso ni otros recursos del host.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-env"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
docker ps -a --filter name=tf-lab-env-check --filter name=tf-lab-inspect --format '  contenedor: {{.Names}}  {{.Status}}'
docker image inspect tf-lab-env:1.0 >/dev/null 2>&1 && echo "  imagen: tf-lab-env:1.0" || echo "  imagen: tf-lab-env:1.0 -> no existe"
[[ -e "$LAB" ]] && { echo "  directorio: $LAB"; find "$LAB" -maxdepth 2 | sed 's/^/    /'; } || echo "  $LAB -> no existe"
echo

for c in tf-lab-env-check tf-lab-inspect; do
  docker inspect "$c" >/dev/null 2>&1 && { echo "Eliminando contenedor $c ..."; docker rm -f "$c" >/dev/null; } || true
done
if [[ -f "$LAB/compose.env.example.yaml" ]]; then
  docker compose -f "$LAB/compose.env.example.yaml" down -v >/dev/null 2>&1 || true
fi
docker image inspect tf-lab-env:1.0 >/dev/null 2>&1 && { echo "Eliminando imagen tf-lab-env:1.0 ..."; docker rmi tf-lab-env:1.0 >/dev/null; } || true
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otros recursos del host."
