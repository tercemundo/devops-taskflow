#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Lab 04: docker commit sencillo (crear imagen desde contenedor)
# Módulo: 02 (Docker & Compose) · Inicial · Fundamentos
#
# Deja armado:
#   - Imagen alpine:latest descargada
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-docker-04-commit"
mkdir -p "$WORK_DIR"

docker pull alpine:latest >/dev/null 2>&1

cat << 'EOF'
=================================================================
ESCENARIO LISTO EN: $WORK_DIR

La imagen alpine:latest YA ESTÁ DESCARGADA.

CONSIGNA:
1. Corré un contenedor interactivo de alpine y creá un archivo dentro:
      docker run -it --name mi-alpine alpine:latest sh
      # Dentro del contenedor:
      echo "hola desde commit" > /mensaje.txt
      exit

   (O en una sola línea sin interactividad:)
      docker run --name mi-alpine alpine:latest sh -c 'echo "hola desde commit" > /mensaje.txt'

2. Verificá que el contenedor existe (estado Exited):
      docker ps -a --filter name=mi-alpine

3. **Hacé commit** del contenedor para crear una NUEVA imagen:
      docker commit mi-alpine mi-usuario/mi-alpine:v1

   Esto crea una imagen nueva con el archivo /mensaje.txt adentro.

4. Verificá la imagen nueva:
      docker images mi-usuario/mi-alpine

5. Probá la imagen nueva corriendo un contenedor y leyendo el archivo:
      docker run --rm mi-usuario/mi-alpine:v1 cat /mensaje.txt
      # Debe salir: hola desde commit

6. Inspeccioná las capas: la imagen nueva tiene una capa extra sobre alpine:
      docker history mi-usuario/mi-alpine:v1
      docker history alpine:latest

7. (Opcional) Agregá metadata al commit (autor, mensaje, cambios):
      docker commit \
        --author "Tu Nombre <tu@email.com>" \
        --message "Agrega archivo mensaje.txt" \
        --change 'CMD ["cat", "/mensaje.txt"]' \
        mi-alpine mi-usuario/mi-alpine:v2

      docker run --rm mi-usuario/mi-alpine:v2
      # Ejecuta el CMD automáticamente

8. Limpieza:
      docker rm -f mi-alpine 2>/dev/null || true
      docker rmi mi-usuario/mi-alpine:v1 mi-usuario/mi-alpine:v2 2>/dev/null || true

=================================================================
EOF
