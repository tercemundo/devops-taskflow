#!/usr/bin/env bash
# ============================================================================
# LAB 07 — Python FastAPI: pip, requirements.txt, pytest, Swagger, Trivy
# Genera una API de sumas/restas con FastAPI, tests, build multi-stage,
# escaneo de seguridad con Trivy y push opt-in a registry local (localhost:5000).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-python-fastapi"
EXPECTED_WORK_DIR="/tmp/lab-cicd-python-fastapi"
OWNER="07_lab_python_fastapi_pip_trivy"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" ]]; then
  [[ -d "$WORK_DIR" ]] || {
    echo "ERROR: WORK_DIR existe y no es un directorio: $WORK_DIR" >&2
    exit 1
  }
  actual_owner="$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)"
  [[ "$actual_owner" == "$OWNER" ]] || {
    echo "ERROR: $WORK_DIR no tiene la guarda de este lab; no se sobrescribe." >&2
    exit 1
  }
fi

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/tests" "$WORK_DIR/.gitea/workflows" "$WORK_DIR/app"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- requirements.txt ---
cat <<'EOF' > requirements.txt
fastapi==0.110.0
uvicorn[standard]==0.29.0
pytest==8.2.0
httpx==0.27.0
EOF

# --- app/main.py: FastAPI con sumas, restas y Swagger automático ---
cat <<'EOF' > app/main.py
"""API FastAPI: suma, resta y healthcheck. Swagger en /docs."""
from fastapi import FastAPI
from pydantic import BaseModel
from typing import Union

app = FastAPI(
    title="TaskFlow CI/CD - Calculadora",
    description="API de sumas y restas con Swagger automático",
    version="1.0.0",
    docs_url="/docs",
    redoc_url="/redoc",
)

class Operacion(BaseModel):
    a: float
    b: float

class Resultado(BaseModel):
    operacion: str
    a: float
    b: float
    resultado: float

@app.get("/healthz", tags=["Health"])
async def healthz():
    return {"status": "ok", "service": "calculadora-fastapi"}

@app.get("/", tags=["Info"])
async def root():
    return {
        "service": "calculadora-fastapi",
        "endpoints": {
            "suma": "POST /suma",
            "resta": "POST /resta",
            "docs": "GET /docs",
            "health": "GET /healthz",
        },
    }

@app.post("/suma", response_model=Resultado, tags=["Operaciones"])
async def suma(op: Operacion):
    return Resultado(operacion="suma", a=op.a, b=op.b, resultado=op.a + op.b)

@app.post("/resta", response_model=Resultado, tags=["Operaciones"])
async def resta(op: Operacion):
    return Resultado(operacion="resta", a=op.a, b=op.b, resultado=op.a - op.b)
EOF

# --- tests/test_app.py ---
cat <<'EOF' > tests/test_app.py
"""Tests unitarios con pytest y httpx (ASGI)."""
import pytest
from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)

def test_healthz():
    r = client.get("/healthz")
    assert r.status_code == 200
    assert r.json() == {"status": "ok", "service": "calculadora-fastapi"}

def test_root():
    r = client.get("/")
    assert r.status_code == 200
    data = r.json()
    assert data["service"] == "calculadora-fastapi"
    assert "suma" in data["endpoints"]
    assert "resta" in data["endpoints"]

def test_suma_positivos():
    r = client.post("/suma", json={"a": 2.5, "b": 3.1})
    assert r.status_code == 200
    data = r.json()
    assert data["operacion"] == "suma"
    assert data["resultado"] == 5.6

def test_suma_negativos():
    r = client.post("/suma", json={"a": -10, "b": 5})
    assert r.status_code == 200
    assert r.json()["resultado"] == -5

def test_resta():
    r = client.post("/resta", json={"a": 10, "b": 4})
    assert r.status_code == 200
    assert r.json()["resultado"] == 6

def test_resta_decimales():
    r = client.post("/resta", json={"a": 5.5, "b": 2.2})
    assert r.status_code == 200
    assert abs(r.json()["resultado"] - 3.3) < 0.001

def test_openapi_schema():
    r = client.get("/openapi.json")
    assert r.status_code == 200
    schema = r.json()
    assert schema["info"]["title"] == "TaskFlow CI/CD - Calculadora"
    assert "/suma" in schema["paths"]
    assert "/resta" in schema["paths"]
EOF

# --- Dockerfile multi-stage: build dependencies / final runtime ---
cat <<'EOF' > Dockerfile
# ============================================================================
# Multi-stage Python: build deps -> runtime ligero sin herramientas de build
# ============================================================================
# ---- build stage: instala dependencias en /install ----
FROM python:3.12-alpine AS builder

RUN apk add --no-cache gcc musl-dev libffi-dev openssl-dev

WORKDIR /install
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ---- final stage: solo runtime + deps preinstaladas ----
FROM python:3.12-alpine

LABEL org.opencontainers.image.title="taskflow-cicd-python-fastapi" \
      org.opencontainers.image.description="FastAPI calculadora con pip, pytest, Trivy" \
      taskflow.lab="07_lab_python_fastapi_pip_trivy"

RUN addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app app

WORKDIR /app

# Copia dependencias precompiladas del builder
COPY --from=builder /install /usr/local

# Copia código de la aplicación
COPY --chown=10001:10001 app/ ./app/

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8000 \
    PYTHONPATH=/app

USER 10001:10001
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
EOF

# --- .dockerignore ---
cat <<'EOF' > .dockerignore
.git/
.gitea/
.docker-config/
__pycache__/
*.py[cod]
.pytest_cache/
.coverage/
tests/
.live-images
.taskflow-lab-owner
Dockerfile
EOF

# --- .gitignore ---
cat <<'EOF' > .gitignore
__pycache__/
*.py[cod]
.pytest_cache/
.coverage/
.docker-config/
.live-images
.taskflow-lab-owner
EOF

# --- Workflow Gitea: build, test, trivy, push opt-in ---
cat <<'EOF' > .gitea/workflows/python-fastapi.yml
name: taskflow-python-fastapi

on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true

env:
  REGISTRY: localhost:5000
  IMAGE_REPOSITORY: taskflow/python-fastapi-calculadora

jobs:
  build-test-trivy:
    name: build-test-trivy
    runs-on: ubuntu-latest
    timeout-minutes: 25
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Ejecutar pruebas unitarias con pytest
        shell: bash
        run: |
          set -euo pipefail
          pip install --no-cache-dir -r requirements.txt pytest httpx
          python -m pytest tests/ -v --tb=short

      - name: Construir la imagen con Docker CLI
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          docker build --tag "$image" .

      - name: Escaneo de vulnerabilidades con Trivy
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          # Instala Trivy si no está
          if ! command -v trivy >/dev/null 2>&1; then
            curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin
          fi
          # Escanea SOLO vulnerabilidades HIGH/CRITICAL, falla si las hay
          trivy image --severity HIGH,CRITICAL --exit-code 1 --no-progress "$image" || {
            echo "TRIVY: se encontraron vulnerabilidades HIGH/CRITICAL"
            exit 1
          }
          echo "TRIVY: sin vulnerabilidades HIGH/CRITICAL"

      - name: Smoke test del contenedor
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          container="tf-cicd-fastapi-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
          cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
          trap cleanup EXIT
          docker run -d --name "$container" \
            --label taskflow.lab=07_lab_python_fastapi_pip_trivy \
            -p 8000:8000 \
            "$image" >/dev/null
          healthy=0
          for attempt in {1..30}; do
            if curl -sf "http://127.0.0.1:8000/healthz" | grep -q '"status":"ok"'; then
              healthy=1
              break
            fi
            sleep 1
          done
          if [[ "$healthy" != "1" ]]; then
            docker logs --tail 50 "$container" >&2 || true
            exit 1
          fi
          # Verifica Swagger
          if ! curl -sf "http://127.0.0.1:8000/openapi.json" | grep -q "calculadora-fastapi"; then
            echo "Swagger no accesible"
            exit 1
          fi

      - name: Login y push sólo en main o ejecución manual
        if: >-
          ${{
            (gitea.event_name == 'push' && gitea.ref == 'refs/heads/main') ||
            gitea.event_name == 'workflow_dispatch'
          }}
        shell: bash
        env:
          REGISTRY_USERNAME: ${{ secrets.REGISTRY_USERNAME }}
          REGISTRY_TOKEN: ${{ secrets.REGISTRY_TOKEN }}
        run: |
          set -euo pipefail
          [[ -n "$REGISTRY_USERNAME" && -n "$REGISTRY_TOKEN" ]] || {
            echo "Faltan los secretos locales REGISTRY_USERNAME/REGISTRY_TOKEN" >&2
            exit 1
          }
          logout() { docker logout "$REGISTRY" >/dev/null 2>&1 || true; }
          trap logout EXIT
          printf '%s' "$REGISTRY_TOKEN" | docker login "$REGISTRY" \
            --username "$REGISTRY_USERNAME" --password-stdin
          docker push "$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
EOF

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
Se generaron: requirements.txt, app/main.py, tests/, Dockerfile multi-stage,
.gitea/workflows/python-fastapi.yml con Trivy (HIGH/CRITICAL).

CONSIGNA (Python FastAPI, pip, pytest, Swagger, Trivy, registry local):
1. Ejecutá pruebas: pip install -r requirements.txt pytest httpx && python -m pytest tests/ -v
2. Construí la imagen multi-stage: docker build -t python-fastapi:local .
3. Verificá que no corre como root (USER 10001:10001).
4. Iniciá el contenedor y probá: /healthz, /suma, /resta, /docs (Swagger), /openapi.json.
5. Revisá el workflow: builtin:checkout, pytest, Trivy (HIGH/CRITICAL), push opt-in a localhost:5000.
6. El answers hace build+test+trivy+smoke local; RUN_GITEA_LIVE=1 publica y descarga tag único.
=================================================================
EOF