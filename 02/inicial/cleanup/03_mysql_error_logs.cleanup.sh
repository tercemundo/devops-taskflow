#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 03: MySQL error logs
# ============================================================================
set -euo pipefail

echo "Limpiando lab 03..."

# Borrar contenedores mysql
docker ps -a --filter "name=mysql" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true
docker ps -a --filter "ancestor=mysql" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true

# Borrar imágenes de commit locales de mysql
docker images --filter "reference=*/mysql*" --filter "reference=!mysql:8.0" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Prune
docker image prune -f >/dev/null 2>&1 || true

echo "OK: lab 03 limpio"
