#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Unidad 01, ejercicio 04: qué componentes tiene Docker
# Basado en las diapositivas 8, 9, 18, 23, 28 y 29 del PPTX.
# ============================================================================
set -euo pipefail

IMAGE="alpine:3.20"

command -v docker >/dev/null 2>&1 || {
  echo "ERROR: primero resolvé 01_instalar_docker_y_compose" >&2
  exit 1
}
docker info >/dev/null 2>&1 || {
  echo "ERROR: el daemon de Docker no responde para este usuario" >&2
  exit 1
}

docker pull "$IMAGE" >/dev/null

cat <<'EOF'
=================================================================
UNIDAD 01 — EJERCICIO 04: RECORRIDO POR EL SISTEMA DOCKER

CONSIGNA:
1. Identificá cliente, daemon, containerd, runc y Compose.
2. Revisá storage driver, cgroups, kernel y arquitectura del Engine.
3. Con recursos exclusivos del lab, diferenciá imagen y contenedor.
4. Inspeccioná estado, procesos, recursos, red y volumen.
5. Cerrá con docker system df para entender el uso de disco.

El ejercicio muestra información del Engine, pero sólo crea, inspecciona y
limpia los recursos etiquetados como pertenecientes a esta unidad.
=================================================================
EOF
