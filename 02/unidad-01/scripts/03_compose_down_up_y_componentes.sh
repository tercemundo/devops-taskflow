#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Unidad 01, ejercicio 03: Compose down/up y sus componentes
# Basado en la diapositiva 38 del PPTX de Docker.
# Crea un proyecto aislado: nunca opera sobre otros proyectos Compose del host.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/opencode/taskflow-u01-compose"
PROJECT="taskflow-u01-compose"

command -v docker >/dev/null 2>&1 || {
  echo "ERROR: primero resolvé 01_instalar_docker_y_compose" >&2
  exit 1
}
docker compose version >/dev/null 2>&1 || {
  echo "ERROR: falta el plugin docker compose" >&2
  exit 1
}

mkdir -p "$WORK_DIR"
cat > "$WORK_DIR/compose.yaml" <<'EOF'
name: taskflow-u01-compose

services:
  web:
    image: nginx:1.27-alpine
    depends_on:
      - worker
    networks:
      - frontend
      - backend
    labels:
      com.taskflow.unit: "02-unidad-01"
      com.taskflow.lab: "03"

  worker:
    image: alpine:3.20
    command: ["sh", "-c", "echo 'worker listo'; while true; do sleep 3600; done"]
    depends_on:
      cache:
        condition: service_healthy
    networks:
      - backend
    labels:
      com.taskflow.unit: "02-unidad-01"
      com.taskflow.lab: "03"

  cache:
    image: redis:7-alpine
    command: ["redis-server", "--appendonly", "yes"]
    volumes:
      - cache-data:/data
    networks:
      - backend
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 2s
      timeout: 2s
      retries: 20
    labels:
      com.taskflow.unit: "02-unidad-01"
      com.taskflow.lab: "03"

networks:
  frontend:
    labels:
      com.taskflow.unit: "02-unidad-01"
      com.taskflow.lab: "03"
  backend:
    internal: true
    labels:
      com.taskflow.unit: "02-unidad-01"
      com.taskflow.lab: "03"

volumes:
  cache-data:
    labels:
      com.taskflow.unit: "02-unidad-01"
      com.taskflow.lab: "03"
EOF

cat <<EOF
=================================================================
UNIDAD 01 — EJERCICIO 03: BAJAR Y SUBIR UN PROYECTO COMPOSE

Archivo generado: $WORK_DIR/compose.yaml
Proyecto aislado: $PROJECT

CONSIGNA:
1. Inventariá servicios, imágenes, redes y volúmenes con docker compose config.
2. Levantá el proyecto una vez para tener un estado que poder bajar.
3. Ejecutá docker compose down y comprobá que se fueron los contenedores,
   pero que el volumen cache-data se conserva.
4. Ejecutá docker compose up -d --wait y revisá todos los componentes con ps.
5. Verificá Nginx, Redis y el worker.

No uses down sobre otro directorio ni sobre los proyectos ya activos del host.
=================================================================
EOF
