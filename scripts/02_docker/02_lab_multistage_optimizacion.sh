#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-multistage"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > app.py
from fastapi import FastAPI
app = FastAPI()

@app.get("/")
def read_root():
    return {"service": "taskflow-api", "optimized": True}
EOF

cat << 'EOF' > requirements.txt
fastapi==0.115.0
uvicorn==0.30.6
cryptography==43.0.1
EOF

# Dockerfile "malo" (pesado, corre como root, incluye compiladores)
cat << 'EOF' > Dockerfile.bad
FROM python:3.12
WORKDIR /app
COPY . .
RUN pip install -r requirements.txt
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Optimizacion Multi-Stage y Seguridad Non-Root):"
echo "1. Construye la imagen pesada: docker build -f Dockerfile.bad -t taskflow-api:bad ."
echo "2. Crea 'Dockerfile.good' usando Multi-Stage Build:"
echo "   - Etapa 1 (builder): python:3.12-slim, instala gcc y compila dependencias en /opt/venv."
echo "   - Etapa 2 (runtime): python:3.12-slim limpio, crea usuario 'appuser' (UID 1001),"
echo "     copia /opt/venv y app.py, y ejecuta con USER 1001."
echo "3. Construye: docker build -f Dockerfile.good -t taskflow-api:good ."
echo "4. Compara tamaños con: docker images | grep taskflow-api"
echo "5. Verifica seguridad: docker run --rm taskflow-api:good id (debe mostrar uid=1001)."
echo "================================================================="
