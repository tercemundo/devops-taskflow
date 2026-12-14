#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 04: docker commit simple
# ============================================================================
set -euo pipefail

echo "Limpiando lab 04..."

# Borrar contenedores mi-alpine
docker ps -a --filter "name=mi-alpine" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true

# Borrar imágenes de commit locales
docker images --filter "reference=*/mi-alpine*" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Prune
docker image prune -f >/dev/null 2>&1 || true

echo "OK: lab 04 limpio"
