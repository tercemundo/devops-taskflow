#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 09: logs con rotación, stats y df
# Módulo: 02_docker
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - contenedor tf-lab-noisy (con su archivo de log rotado en el daemon)
#   - /tmp/lab-docker-logs (app/noisy.sh)
# NO TOCA: los .sh/.md del curso ni otros recursos del host.
#   En particular NO ejecuta 'docker system prune' ni 'docker volume prune':
#   en este host hay proyectos en producción con datos que no son del lab.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-docker-logs"

case "$LAB" in
  /tmp/lab-docker-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if docker inspect tf-lab-noisy >/dev/null 2>&1; then
  echo "  contenedor: tf-lab-noisy  ($(docker inspect --format '{{.State.Status}}' tf-lab-noisy))"
  echo "  log del daemon: $(docker inspect --format '{{.LogPath}}' tf-lab-noisy)"
else
  echo "  contenedor: tf-lab-noisy -> no existe (ya limpio)"
fi
[[ -e "$LAB" ]] && { echo "  directorio: $LAB"; find "$LAB" -maxdepth 2 | sed 's/^/    /'; } || echo "  $LAB -> no existe"
echo

docker inspect tf-lab-noisy >/dev/null 2>&1 && { echo "Eliminando contenedor tf-lab-noisy (con sus logs) ..."; docker rm -f tf-lab-noisy >/dev/null; } || true
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: scripts/, soluciones/, cleanup/ ni otros recursos del host."
