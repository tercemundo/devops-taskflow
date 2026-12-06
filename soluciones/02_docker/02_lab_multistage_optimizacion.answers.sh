#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 02: multi-stage build y non-root
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/02_lab_multistage_optimizacion.answers.sh
# Crea: imágenes taskflow-api:bad y taskflow-api:good y el contenedor
# temporal tf-lab-api-good (puerto 18081) para probar la API.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/02_lab_multistage_optimizacion.sh"
WORK_DIR="/tmp/lab-docker-multistage"
PORT=18081

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/Dockerfile.bad" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — imagen 'mala' (pesada, root, compiladores incluidos)"
docker build -q -f Dockerfile.bad -t taskflow-api:bad . >/dev/null

step "Paso 2 — Dockerfile.good: multi-stage + usuario non-root"
cat << 'EOF' > Dockerfile.good
# --- Etapa 1: builder (compila dependencias en un venv) ---
FROM python:3.12-slim AS builder
RUN apt-get update && apt-get install -y --no-install-recommends gcc \
    && rm -rf /var/lib/apt/lists/*
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# --- Etapa 2: runtime (sin gcc, sin cache, usuario no privilegiado) ---
FROM python:3.12-slim
RUN useradd --create-home --uid 1001 appuser
COPY --from=builder /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
WORKDIR /app
COPY app.py .
USER 1001
EXPOSE 8000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
EOF

step "Paso 3 — construir la imagen optimizada"
docker build -q -f Dockerfile.good -t taskflow-api:good . >/dev/null

step "Paso 4 — comparar tamaños"
docker images --format '  {{.Repository}}:{{.Tag}}\t{{.Size}}' taskflow-api
SIZE_BAD=$(docker image inspect taskflow-api:bad --format '{{.Size}}')
SIZE_GOOD=$(docker image inspect taskflow-api:good --format '{{.Size}}')
echo "  bad:  $((SIZE_BAD / 1024 / 1024)) MB"
echo "  good: $((SIZE_GOOD / 1024 / 1024)) MB"

step "Paso 5 — seguridad: corre como uid=1001"
ID_OUT=$(docker run --rm --entrypoint id taskflow-api:good)
echo "  $ID_OUT"

step "Paso 6 — la API optimizada responde"
docker rm -f tf-lab-api-good >/dev/null 2>&1 || true
docker run -d --name tf-lab-api-good -p $PORT:8000 taskflow-api:good >/dev/null
for i in $(seq 1 30); do
  if curl -sf http://localhost:$PORT/ >/dev/null 2>&1; then break; fi
  sleep 1
done
echo "  respuesta: $(curl -s http://localhost:$PORT/)"
docker rm -f tf-lab-api-good >/dev/null

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "la imagen good es más chica que bad"   '[[ "$SIZE_GOOD" -lt "$SIZE_BAD" ]]'
check "corre como uid=1001 (appuser)"         '[[ "$ID_OUT" == *"uid=1001"* ]]'
check "la API responde optimized=true"        'docker run -d --name tf-lab-api-good -p '"$PORT"':8000 taskflow-api:good >/dev/null && sleep 4 && curl -sf http://localhost:'"$PORT"'/ | grep "\"optimized\":true" >/dev/null && docker rm -f tf-lab-api-good >/dev/null'
check "la imagen runtime no tiene gcc"        '! docker run --rm --entrypoint sh taskflow-api:good -c "command -v gcc" >/dev/null 2>&1'
check "existe Dockerfile.good multi-stage"    'grep -q "AS builder" Dockerfile.good && grep -q "^USER 1001" Dockerfile.good'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
