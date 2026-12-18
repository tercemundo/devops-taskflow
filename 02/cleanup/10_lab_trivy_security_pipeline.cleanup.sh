#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 10: Pipeline CI/CD con Trivy
# ============================================================================
set -euo pipefail

echo "Limpiando lab 10..."

# Borrar contenedores de la app
docker ps -a --filter "ancestor=taskflow-api" --format "{{.ID}}" | xargs -r docker rm -f 2>/dev/null || true

# Borrar imágenes del lab
docker images --filter "reference=taskflow-api*" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Borrar imágenes de builder de trivy (si las hay)
docker images --filter "reference=*trivy*" --format "{{.ID}}" | xargs -r docker rmi -f 2>/dev/null || true

# Prune
docker image prune -f >/dev/null 2>&1 || true

echo "OK: lab 10 limpio"
