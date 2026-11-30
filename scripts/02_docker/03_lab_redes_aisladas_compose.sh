#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-redes"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > compose.broken.yaml
services:
  db:
    image: mariadb:11.4
    environment:
      MARIADB_ROOT_PASSWORD: rootsecret
      MARIADB_DATABASE: taskflow
    ports:
      - "3306:3306" # MAL: Expone la DB a toda la red del host

  api:
    image: python:3.12-slim
    command: ["sh", "-c", "python -c 'import socket; s=socket.create_connection(("db", 3306), 2); print("DB CONECTADA OK")' && sleep 3600"]
    depends_on:
      - db # MAL: No espera a que MariaDB este realmente lista (service_healthy)
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Redes Internas y Healthchecks en Compose):"
echo "1. Ejecuta 'docker compose -f compose.broken.yaml up' y observa como 'api' falla"
echo "   porque intenta conectarse antes de que MariaDB inicialice."
echo "2. Crea 'compose.fixed.yaml' aplicando buenas practicas:"
echo "   - Elimina 'ports: 3306:3306' de 'db'."
echo "   - Crea dos redes: 'frontend-net' y 'backend-net' (con internal: true)."
echo "   - Conecta 'db' solo a 'backend-net' y 'api' a ambas redes."
echo "   - Agrega healthcheck a 'db' (healthcheck.sh --connect --innodb_initialized)"
echo "     y usa 'depends_on: db: condition: service_healthy' en 'api'."
echo "================================================================="
