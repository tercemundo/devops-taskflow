#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Unidad 01, ejercicio 02: entrar al sistema de un contenedor
# Basado en las diapositivas 24, 28 y 95 del PPTX de Docker.
# ============================================================================
set -euo pipefail

IMAGE="alpine:3.20"
CONTAINER="taskflow-u01-shell"

command -v docker >/dev/null 2>&1 || {
  echo "ERROR: primero resolvé 01_instalar_docker_y_compose" >&2
  exit 1
}
docker info >/dev/null 2>&1 || {
  echo "ERROR: el daemon de Docker no responde para este usuario" >&2
  exit 1
}

docker pull "$IMAGE" >/dev/null

cat <<EOF
=================================================================
UNIDAD 01 — EJERCICIO 02: ENTRAR A UN CONTENEDOR

La imagen $IMAGE ya está disponible.

CONSIGNA:
1. Creá un contenedor llamado $CONTAINER que quede activo.
2. Compará el sistema operativo del host con el del contenedor.
3. Entrá con docker exec a una shell del MISMO contenedor.
4. Dentro, revisá /etc/os-release, el hostname y los procesos; creá el
   archivo /tmp/taskflow-sesion.txt y salí con exit.
5. Comprobá que el contenedor sigue activo y que el archivo quedó creado.

La sesión es interactiva cuando ejecutás la solución en una terminal real.
El contenedor y la imagen son independientes de los demás servicios del host.
=================================================================
EOF
