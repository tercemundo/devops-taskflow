#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-buildargs"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app"
cd "$WORK_DIR"

cat << 'EOF' > app/Dockerfile
ARG BASE_IMAGE=python:3.12-slim
FROM ${BASE_IMAGE}
LABEL tf.lab.ejercicio="07-buildargs"

# --- ARG: sólo existen durante el BUILD (no quedan en la imagen) ---
ARG APP_VERSION=0.0.0
ARG BUILD_DATE=unknown

# --- ENV: quedan en la imagen y en cada proceso del contenedor ---
ENV APP_VERSION=${APP_VERSION} \
    APP_BUILT_AT=${BUILD_DATE} \
    PYTHONUNBUFFERED=1

LABEL tf.lab.version="${APP_VERSION}" \
      tf.lab.built="${BUILD_DATE}"

WORKDIR /app

# Capa 1: dependencias primero => se cachea si NO cambia requirements.txt
COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

# Capa 2: el codigo, que cambia mas seguido
COPY greeting.py /app/greeting.py

CMD ["python3", "/app/greeting.py"]
EOF

cat << 'EOF' > app/greeting.py
import os
print("TaskFlow build args demo")
print("  APP_VERSION  =", os.getenv("APP_VERSION"))
print("  APP_BUILT_AT =", os.getenv("APP_BUILT_AT"))
EOF

printf 'six==1.17.0\n' > app/requirements.txt

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (ARG/ENV, LABEL y cache de capas):"
echo "1. Construye con valores por defecto:"
echo "   docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app"
echo "2. Reconstruye SIN tocar nada: debe usar la cache de todas las capas:"
echo "   docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app"
echo "   # buscar 'CACHED' en la salida"
echo "3. Tocá SOLO el código (no requirements.txt) y reconstruí:"
echo "   touch app/greeting.py"
echo "   docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app"
echo "   # la capa de pip debe seguir en CACHED: eso es el orden de capas"
echo "4. Inyectá valores en el build con --build-arg (como un 'config deployment'):"
echo "   docker build --build-arg APP_VERSION=1.2.3 \\"
echo "     --build-arg BUILD_DATE=\$(date -u +%FT%TZ) \\"
echo "     -t tf-lab-build:1.2.3 -f app/Dockerfile app"
echo "5. Verificá que los valores quedaron en LABEL y ENV:"
echo "   docker inspect --format '{{json .Config.Labels}}' tf-lab-build:1.2.3 | python3 -m json.tool"
echo "   docker inspect --format '{{json .Config.Env}}'  tf-lab-build:1.2.3 | python3 -m json.tool"
echo "   docker run --rm tf-lab-build:1.2.3"
echo "   # APP_VERSION aparece (ENV); la ARG 'BASE_IMAGE' NO aparece (sólo vive en el build)"
echo "6. Mirá el historial de capas y su tamaño:"
echo "   docker history tf-lab-build:1.2.3 --format 'table {{.Size}}\t{{.CreatedBy}}' --no-trunc"
echo "7. Construcción completa sin cache (para comparar tiempos):"
echo "   time docker build --no-cache --progress=plain -t tf-lab-build:nocache -f app/Dockerfile app"
echo "8. Buenas prácticas incluidas en este Dockerfile:"
echo "   - COPY requirements.txt ANTES del COPY del código => capa de dependencias cacheada"
echo "   - pip install con --no-cache-dir => imagen más liviana"
echo "   - .dockerignore para no subir basura al contexto de build"
printf '%s\n' "   Crealo ahora:" "   printf 'app/__pycache__/\n*.md\n.git\n' > $WORK_DIR/.dockerignore"
echo "================================================================="
