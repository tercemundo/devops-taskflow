#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-env"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app"
cd "$WORK_DIR"

cat << 'EOF' > app/Dockerfile
FROM alpine:3.20
LABEL tf.lab.ejercicio="06-env"
WORKDIR /opt/app
COPY showenv.sh /usr/local/bin/showenv
RUN chmod +x /usr/local/bin/showenv
CMD ["showenv"]
EOF

cat << 'EOF' > app/showenv.sh
#!/bin/sh
echo "=== variables de entorno del proceso ==="
env | sort | grep -E '^(APP_|DB_|LOG_|TASKFLOW_)' || echo "(ninguna APP_/DB_/LOG_ definida)"
echo "=== fin ==="
EOF
chmod +x app/showenv.sh

cat << 'EOF' > app.env
APP_ENV=staging
LOG_LEVEL=info
DB_HOST=mariadb
DB_PORT=3306
EOF

cat << 'EOF' > .env
# archivo para docker compose (nunca commitear uno real con secretos)
TASKFLOW_SECRET=cambia-esto
APP_ENV=production
EOF

cat << 'EOF' > compose.env.example.yaml
services:
  api:
    image: alpine:3.20
    command: ["sh", "-c", "env | sort && sleep 5"]
    env_file:
      - app.env            # todas las claves del archivo
    environment:
      APP_ENV: production   # tiene prioridad sobre env_file
      LOG_LEVEL: debug
EOF

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (docker run -e, --env-file y compose):"
echo "0. Construye la imagen de demostración:"
echo "   docker build -t tf-lab-env:1.0 -f $WORK_DIR/app/Dockerfile $WORK_DIR/app"
echo "1. Pasa valores con -e en línea de comando:"
echo "   docker run --rm -e APP_ENV=production -e LOG_LEVEL=debug tf-lab-env:1.0"
echo "   docker run --rm -e APP_ENV=production alpine:3.20 printenv APP_ENV"
echo "   # -e SIN valor toma la variable del entorno del HOST (si existe):"
echo "   MY_VAR=desde_el_host docker run --rm -e MY_VAR alpine:3.20 printenv MY_VAR"
echo "2. Pasá muchas variables de golpe con --env-file (sin 'export', formato KEY=VAL):"
echo "   docker run --rm --env-file $WORK_DIR/app.env alpine:3.20 printenv | grep -E '^(APP_|DB_|LOG_)'"
echo "   docker run --rm --env-file $WORK_DIR/app.env tf-lab-env:1.0"
echo "3. Verificá lo que el daemon realmente guardó (queda en la config del contenedor):"
echo "   CID=\$(docker run -d --env-file $WORK_DIR/app.env alpine:3.20 sleep 300)"
echo "   docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' \$CID"
echo "   docker exec \$CID printenv DB_HOST"
echo "   docker rm -f \$CID"
echo "4. Jerarquía de prelación (de menor a mayor):"
echo "   Dockerfile ENV  <  --env-file  <  -e  <  comando que sobreescribe"
echo "   docker run --rm --env-file $WORK_DIR/app.env -e LOG_LEVEL=trace alpine:3.20 printenv LOG_LEVEL"
echo "   # -> trace   (el -e gana sobre el archivo)"
echo "5. Compose: env_file vs environment (ver compose.env.example.yaml):"
echo "   docker compose -f $WORK_DIR/compose.env.example.yaml run --rm api"
echo "6. Consejo de seguridad: las -e se ven con 'docker inspect' de cualquier usuario"
echo "   con permiso sobre el daemon. Para secretos usá archivos montados (volumes)"
echo "   o Docker/Compose Secrets."
echo "================================================================="
