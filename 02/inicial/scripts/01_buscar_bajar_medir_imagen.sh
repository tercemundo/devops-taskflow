#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Lab 01: Buscar, bajar y medir una imagen en Docker Hub
# Módulo: 02 (Docker & Compose) · Inicial · Fundamentos
#
# Deja armado:
#   - Nada persistente: todo se limpia con el cleanup
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-docker-01-imagen"
mkdir -p "$WORK_DIR"

cat << 'EOF'
=================================================================
ESCENARIO LISTO EN: $WORK_DIR

CONSIGNA:
1. Buscá la imagen "alpine" en Docker Hub desde la CLI:
      docker search alpine --limit 5

2. Bajá la imagen alpine:latest:
      docker pull alpine:latest

3. Medí cuánto pesa la imagen descargada:
      docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
      docker image inspect alpine:latest --format '{{.Size}}'   # bytes exactos

4. Probá que funciona corriendo un comando simple:
      docker run --rm alpine:latest echo "hola desde alpine"

5. (Opcional) Compará con otra imagen chica, p.ej. busybox:
      docker pull busybox:latest
      docker images busybox:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"

=================================================================
EOF
