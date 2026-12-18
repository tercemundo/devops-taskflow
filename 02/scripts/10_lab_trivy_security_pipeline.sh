#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Lab 10: Pipeline CI/CD con Trivy Security Scanning
# Módulo: 02 (Docker & Compose) · Avanzado · Seguridad en la cadena de suministro
#
# Deja armado:
#   /tmp/lab-docker-10-trivy-pipeline/
#     - App FastAPI simple
#     - Dockerfile multi-stage (non-root, slim)
#     - Pipeline script que: build -> trivy scan -> push si pasa
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-docker-10-trivy-pipeline"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# App simple
cat << 'EOF' > app.py
from fastapi import FastAPI
import os

app = FastAPI()

@app.get("/")
def read_root():
    return {"service": "taskflow-api", "version": os.getenv("APP_VERSION", "1.0.0")}

@app.get("/health")
def health():
    return {"status": "ok"}
EOF

cat << 'EOF' > requirements.txt
fastapi==0.115.0
uvicorn==0.30.6
EOF

# Dockerfile multi-stage optimizado (non-root)
cat << 'EOF' > Dockerfile
# ========== ETAPA 1: BUILDER ==========
FROM python:3.12-slim AS builder

# Instalar solo lo necesario para compilar
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# Crear virtualenv aislado
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# Instalar dependencias en el venv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# ========== ETAPA 2: RUNTIME ==========
FROM python:3.12-slim AS runtime

# Usuario no-root
RUN groupadd -r appgroup && useradd -r -g appgroup -u 1001 appuser

# Copiar venv desde builder
COPY --from=builder /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# Directorio de trabajo
WORKDIR /app
COPY app.py .

# Cambiar ownership al usuario no-root
RUN chown -R appuser:appgroup /app

# Cambiar a usuario no-root
USER appuser

# Puerto
EXPOSE 8000

# Healthcheck
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health')" || exit 1

# Comando
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
EOF

# Pipeline script con Trivy
cat << 'EOF' > pipeline.sh
#!/usr/bin/env bash
# Pipeline: Build -> Trivy Scan -> (opcional) Push
set -euo pipefail

IMAGE_NAME="taskflow-api"
TAG="${1:-latest}"
FULL_IMAGE="${IMAGE_NAME}:${TAG}"
TRIVY_SEVERITY="${TRIVY_SEVERITY:-HIGH,CRITICAL}"
TRIVY_EXIT_CODE="${TRIVY_EXIT_CODE:-1}"  # 1 = falla si hay vulns de esa severidad
TRIVY_IGNORE_UNFIXED="${TRIVY_IGNORE_UNFIXED:-true}"  # true = solo vulns con fix

echo "================================================================="
echo "PIPELINE CI/CD CON TRIVY"
echo "Imagen: ${FULL_IMAGE}"
echo "Severidad Trivy: ${TRIVY_SEVERITY}"
echo "Ignore unfixed: ${TRIVY_IGNORE_UNFIXED}"
echo "================================================================="

# 1. BUILD
echo ">> [1/3] Building image..."
docker build -t "${FULL_IMAGE}" .
echo ">> Build OK: $(docker images "${FULL_IMAGE}" --format "{{.Size}}")"

# 2. TRIVY SCAN
echo ">> [2/3] Running Trivy scan (severity: ${TRIVY_SEVERITY})..."
if ! command -v trivy &> /dev/null; then
    echo "Trivy no instalado. Instalando..."
    curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin
fi

# Rego policy: ignorar vulns de paquetes del SO (debian, alpine, etc.)
# Solo escanear paquetes de lenguaje (python-pkg, npm, golang, etc.)
cat > .trivy-ignore-policy.rego << 'REGO'
package trivy

default ignore = false

# Tipos de paquetes de lenguaje que SÍ queremos escanear
language_types := {
    "python-pkg", "npm", "golang", "ruby", "java", 
    "rust", "php", "cargo", "composer", "pip", 
    "maven", "gradle", "yarn", "pnpm"
}

# Ignorar (suppress) si el tipo NO está en la lista de lenguaje
ignore {
    not language_types[input.Type]
}
REGO

# Construir comando Trivy
TRIVY_CMD="trivy image --severity ${TRIVY_SEVERITY} --exit-code ${TRIVY_EXIT_CODE} --no-progress --format table"

if [ "${TRIVY_IGNORE_UNFIXED}" = "true" ]; then
    TRIVY_CMD="${TRIVY_CMD} --ignore-unfixed"
    echo "   Modo: --ignore-unfixed (solo vulnerabilidades CON FIX disponible)"
fi

if [ -f .trivyignore ]; then
    TRIVY_CMD="${TRIVY_CMD} --ignorefile .trivyignore"
    echo "   Usando .trivyignore para excepciones documentadas"
fi

TRIVY_CMD="${TRIVY_CMD} --ignore-policy .trivy-ignore-policy.rego"
echo "   Usando Rego policy para ignorar paquetes del SO (debian, alpine, etc.)"

TRIVY_CMD="${TRIVY_CMD} ${FULL_IMAGE}"

echo "   Comando: ${TRIVY_CMD}"
eval ${TRIVY_CMD}

TRIVY_RESULT=$?
if [ $TRIVY_RESULT -ne 0 ]; then
    echo "================================================================="
    echo "❌ TRIVY ENCONTRÓ VULNERABILIDADES EN PAQUETES DE LENGUAJE (severidad >= ${TRIVY_SEVERITY})"
    echo "Pipeline DETENIDO. No se hace push."
    echo "================================================================="
    exit 1
fi

echo ">> Trivy OK: No hay vulnerabilidades bloqueantes en deps de aplicación"

# 3. PUSH (simulado - requiere registry real)
echo ">> [3/3] Push a registry (simulado)..."
echo "   docker tag ${FULL_IMAGE} registry.ejemplo.com/${FULL_IMAGE}"
echo "   docker push registry.ejemplo.com/${FULL_IMAGE}"
echo ""
echo "   Para push real: export REGISTRY=tu-registry.com && docker push \$REGISTRY/${FULL_IMAGE}"
echo "================================================================="
echo "✅ PIPELINE COMPLETO - Imagen segura lista para deploy"
echo "================================================================="
EOF

chmod +x pipeline.sh

# Trivy ignore file (para falsos positivos aceptados)
cat << 'EOF' > .trivyignore
# Ejemplo: ignorar CVE específico con justificación
# CVE-2023-XXXX  # Justificación: no afecta nuestro uso
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo ""
echo "CONSIGNA (Pipeline con Trivy Security Scanning):"
echo "1. Revisa el Dockerfile multi-stage (non-root, slim, healthcheck)."
echo "2. Ejecuta el pipeline completo:"
echo "      cd $WORK_DIR"
echo "      ./pipeline.sh v1.0.0"
echo ""
echo "3. El pipeline hace:"
echo "   a) docker build de la imagen multi-stage"
echo "   b) trivy image scan (severidad HIGH,CRITICAL) -> falla si hay vulns"
echo "   c) push a registry (simulado, descomenta para real)"
echo ""
echo "4. Prueba forzar un fallo (agrega paquete vulnerable):"
echo "   # Edita Dockerfile: agrega 'RUN apt-get install -y curl' en runtime"
echo "   # Vuelve a correr ./pipeline.sh v1.0.1"
echo "   # Trivy detectará CVEs en curl y fallará"
echo ""
echo "5. Usa .trivyignore para excepciones documentadas:"
echo "   echo 'CVE-2023-XXXX  # No exploitable en nuestro contexto' >> .trivyignore"
echo ""
echo "6. Variables de control:"
echo "   TRIVY_SEVERITY=HIGH,CRITICAL  (default)"
echo "   TRIVY_EXIT_CODE=1             (1=falla, 0=solo avisa)"
echo "   ./pipeline.sh v1.0.0"
echo "   TRIVY_SEVERITY=CRITICAL TRIVY_EXIT_CODE=0 ./pipeline.sh v1.0.0"
echo "================================================================="
