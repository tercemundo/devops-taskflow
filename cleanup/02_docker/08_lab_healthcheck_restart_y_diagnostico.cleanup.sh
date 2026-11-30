#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 08: healthcheck, restart y diagnóstico
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - contenedores tf-lab-web (healthcheck + restart) y tf-lab-crash (crash-loop)
#   - imagen tf-lab-web:1.0
#   - /tmp/lab-docker-health (Dockerfile, server.py)
# NO TOCA: los .sh/.md del curso ni otros recursos del host.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-health"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
for c in tf-lab-web tf-lab-crash; do
  if docker inspect "$c" >/dev/null 2>&1; then
    echo "  contenedor: $c  ($(docker inspect --format '{{.State.Status}}' "$c"))"
  else
    echo "  contenedor: $c -> no existe (ya limpio)"
  fi
done
docker image inspect tf-lab-web:1.0 >/dev/null 2>&1 && echo "  imagen: tf-lab-web:1.0" || echo "  imagen: tf-lab-web:1.0 -> no existe"
[[ -e "$LAB" ]] && echo "  directorio: $LAB" || echo "  $LAB -> no existe"
echo

for c in tf-lab-web tf-lab-crash; do
  docker inspect "$c" >/dev/null 2>&1 && { echo "Eliminando contenedor $c ..."; docker rm -f "$c" >/dev/null; } || true
done
docker image inspect tf-lab-web:1.0 >/dev/null 2>&1 && { echo "Eliminando imagen tf-lab-web:1.0 ..."; docker rmi tf-lab-web:1.0 >/dev/null; } || true
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada (puertos 18090/18091 liberados)."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otros recursos del host."
