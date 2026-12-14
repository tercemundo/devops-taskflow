#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Lab 02: Borrar una imagen bajada (cache local de Docker)
# Módulo: 02 (Docker & Compose) · Inicial · Fundamentos
#
# Deja armado:
#   - Imagen alpine:latest ya descargada para que la borres
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-docker-02-borrar"
mkdir -p "$WORK_DIR"

# Pre-bajamos alpine para que el alumno la tenga que borrar
docker pull alpine:latest >/dev/null 2>&1

cat << 'EOF'
=================================================================
ESCENARIO LISTO EN: $WORK_DIR

La imagen alpine:latest YA ESTÁ DESCARGADA en tu cache local.
Verificá:
    docker images alpine:latest

CONSIGNA:
1. Borrá la imagen alpine:latest usando su tag:
      docker rmi alpine:latest

2. Verificá que ya no está:
      docker images alpine:latest
      # (no debe aparecer nada)

3. Volvé a bajarla para confirmar que se re-descarga:
      docker pull alpine:latest
      docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"

4. Borrála ahora por su IMAGE ID (forma alternativa):
      # Primero averiguá el ID
      docker images -q alpine:latest
      # Después borrála con el ID
      docker rmi <ID>

5. Limpieza total: borrá todas las imágenes no usadas (dangling + sin tag):
      docker image prune -f

=================================================================
EOF
