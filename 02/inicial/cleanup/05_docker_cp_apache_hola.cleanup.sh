#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 05: docker cp Apache hola mundo
# ============================================================================
set -euo pipefail

echo "Limpiando lab 05..."

# Borrar contenedores apache
docker ps -a --filter "name=mi-apache" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true
docker ps -a --filter "name=test-apache" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true
docker ps -a --filter "ancestor=httpd" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true

# Borrar imágenes de commit locales
docker images --filter "reference=*/mi-apache*" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Prune
docker image prune -f >/dev/null 2>&1 || true

# Limpiar archivo temporal
rm -f /tmp/hola.html

echo "OK: lab 05 limpio"
