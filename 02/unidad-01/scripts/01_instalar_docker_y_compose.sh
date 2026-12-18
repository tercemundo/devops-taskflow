#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Unidad 01, ejercicio 01: instalar Docker Engine y Compose
# Basado en las diapositivas 8, 38 y 44 del PPTX de Docker.
# No instala nada: la solución ejecutable realiza la instalación si hace falta.
# ============================================================================
set -euo pipefail

cat <<'EOF'
=================================================================
UNIDAD 01 — EJERCICIO 01: INSTALAR DOCKER ENGINE Y COMPOSE

CONSIGNA:
1. Identificá un sistema Debian o Ubuntu con apt y comprobá si Docker ya
   está instalado.
2. Si falta, configurá el repositorio oficial de Docker e instalá:
   docker-ce, docker-ce-cli, containerd.io, docker-buildx-plugin y
   docker-compose-plugin.
3. Habilitá el servicio docker y agregá tu usuario al grupo docker sólo si
   todavía no pertenece. Después de agregarlo, abrí una sesión nueva.
4. Verificá el cliente, el daemon y Compose con:
       docker --version
       docker compose version
       docker info

La solución es idempotente: si Docker y Compose ya funcionan, NO los
reinstala ni cambia paquetes del sistema.
=================================================================
EOF
