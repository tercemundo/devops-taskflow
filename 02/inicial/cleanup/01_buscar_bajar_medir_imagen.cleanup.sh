#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01: Buscar, bajar y medir imagen
# ============================================================================
set -euo pipefail

echo "Limpiando lab 01..."

# Borrar contenedores que puedan quedar
docker ps -a --filter "ancestor=alpine" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true

# Borrar imágenes de prueba (no alpine:latest porque es base común)
docker images --filter "reference=*/alpine*" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Borrar busybox si se usó
docker rmi busybox:latest 2>/dev/null || true

echo "OK: lab 01 limpio"
