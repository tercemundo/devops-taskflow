#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02: Borrar imagen del cache
# ============================================================================
set -euo pipefail

echo "Limpiando lab 02..."

# Borrar contenedores basados en alpine
docker ps -a --filter "ancestor=alpine" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true

# Borrar imágenes de prueba (commit locales, etc.)
docker images --filter "reference=*/mi-alpine*" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true
docker images --filter "reference=*/alpine*" --filter "reference=!alpine:latest" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Prune de imágenes dangling
docker image prune -f >/dev/null 2>&1 || true

echo "OK: lab 02 limpio"
