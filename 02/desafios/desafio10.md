MÓDULO 02 · DOCKER & COMPOSE

Pipeline con Trivy Security Scanning
Desafío · 10_lab_trivy_security_pipeline

Objetivo
Resolver el ejercicio Pipeline con Trivy Security Scanning del módulo 02. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-10-trivy-pipeline

Imágenes

python:3.12-slim

Consigna
1. Revisa el Dockerfile multi-stage (non-root, slim, healthcheck).
2. Ejecuta el pipeline completo: cd /tmp/lab-docker-10-trivy-pipeline ./pipeline.sh v1.0.0
3. El pipeline hace: a) docker build de la imagen multi-stage b) trivy image scan (severidad
HIGH,CRITICAL) -> falla si hay vulns c) push a registry (simulado, descomenta para real)
4. Prueba forzar un fallo (agrega paquete vulnerable): # Edita Dockerfile: agrega 'RUN apt-get
install -y curl' en runtime # Vuelve a correr ./pipeline.sh v1.0.1 # Trivy detectará CVEs en curl y
fallará
5. Usa .trivyignore para excepciones documentadas: echo 'CVE-2023-XXXX # No exploitable en
nuestro contexto' >> .trivyignore
6. Variables de control: TRIVY_SEVERITY=HIGH,CRITICAL (default) TRIVY_EXIT_CODE=1 (1=falla,
0=solo avisa) ./pipeline.sh v1.0.0 TRIVY_SEVERITY=CRITICAL TRIVY_EXIT_CODE=0 ./pipeline.sh
v1.0.0
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Entender el Dockerfile Multi-Stage (Seguro por Diseño)
# ETAPA 1: BUILDER (compila dependencias)
FROM python:3.12-slim AS builder
RUN apt-get update && apt-get install -y --no-install-recommends \
gcc libpq-dev && rm -rf /var/lib/apt/lists/*
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
# ETAPA 2: RUNTIME (solo lo necesario para correr)
FROM python:3.12-slim AS runtime
RUN groupadd -r appgroup && useradd -r -g appgroup -u 1001 appuser
COPY --from=builder /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
WORKDIR /app
COPY app.py .
RUN chown -R appuser:appgroup /app
USER appuser
# <--- CLAVE: non-root
EXPOSE 8000
HEALTHCHECK ...
# <--- CLAVE: observabilidad
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]

Puntos de seguridad:
CapaQué hacePor qué importa python:3.12-slim Base mínima (~120 MB vs ~1 GB full)Menor
superficie de ataque Multi-stageCompiladores solo en builderRuntime sin gcc, make, etc. useradd u 1001 + USER appuser Corre como non-rootSi hay escape, no es root HEALTHCHECK Verifica
/health Kubernetes/Docker detectan fallos --no-install-recommends + rm -rf
/var/lib/apt/lists/ Limpia cache aptImagen más chica

El Pipeline (`pipeline.sh`) — Versión Práctica para Producción
#!/usr/bin/env bash
set -euo pipefail
IMAGE_NAME="taskflow-api"
TAG="${1:-latest}"
FULL_IMAGE="${IMAGE_NAME}:${TAG}"
TRIVY_SEVERITY="${TRIVY_SEVERITY:-HIGH,CRITICAL}"
TRIVY_EXIT_CODE="${TRIVY_EXIT_CODE:-1}"
TRIVY_IGNORE_UNFIXED="${TRIVY_IGNORE_UNFIXED:-true}"

# true = solo vulns CON FIX

# 1. BUILD
docker build -t "${FULL_IMAGE}" .
# 2. TRIVY SCAN
trivy image \
--severity "${TRIVY_SEVERITY}" \
--exit-code "${TRIVY_EXIT_CODE}" \
--no-progress \
--format table \
${TRIVY_IGNORE_UNFIXED:+"--ignore-unfixed"} \
${TRIVY_IGNOREFILE:+"--ignorefile .trivyignore"} \
"${FULL_IMAGE}"
# 3. PUSH (solo si Trivy pasa)
# docker tag ... && docker push ...

### Variables de control
VariableDefaultQué hace TRIVY_SEVERITY HIGH,CRITICAL Qué severidades escanear
TRIVY_EXIT_CODE 1 1 = falla pipeline si hay vulns; 0 = solo avisa TRIVY_IGNORE_UNFIXED true true
= --ignore-unfixed (solo vulns con fix); false = todas TRIVY_IGNOREFILE (auto si existe
.trivyignore)Usa .trivyignore para excepciones
# Pipeline estándar (recomendado): ignora vulns sin fix + excepciones documentadas
./pipeline.sh v1.0.0
# Estricto: NO ignora unfixed (muestra todo, incl. vulns sin fix en base image)
TRIVY_IGNORE_UNFIXED=false ./pipeline.sh v1.0.0
# Permisivo: solo avisa, no falla
TRIVY_EXIT_CODE=0 ./pipeline.sh v1.0.0
# Solo CRITICAL
TRIVY_SEVERITY=CRITICAL ./pipeline.sh v1.0.0

### Por qué --ignore-unfixed es la práctica recomendada

✅

❌

❌
✅

EscenarioSin --ignore-unfixed Con --ignore-unfixed Base image (debian) con CVE sin fix
Falla
pipeline (ruido)
Ignora (no hay fix hoy) Tu dep Python con CVE sin fix
Falla pipeline
Ignora
(esperas upstream) Tu dep Python con CVE CON fix
Detecta
Detecta (actionable!) CVE en
.trivyignore justificado
Suprimido
Suprimido

✅

✅

✅

✅

Regla de oro: Solo falla el pipeline por vulnerabilidades actionable (con fix disponible). Las vulns sin
fix en base images o deps upstream son ruido operativo; se manejan con rebuilds programados, no
bloqueando deploys.

Trivy — Qué escanea y cómo interpretar
trivy image --severity HIGH,CRITICAL taskflow-api:v1.0.0

Salida típica:
taskflow-api:v1.0.0 (python:3.12-slim)
========================================
Total: 0 (UNKNOWN: 0, LOW: 0, MEDIUM: 0, HIGH: 0, CRITICAL: 0)

Si hay vulnerabilidades:
taskflow-api:vuln (python:3.12-slim)
========================================
Total: 3 (HIGH: 2, CRITICAL: 1)
LIBRARY
curl
curl
openssl

VULNERABILITY
CVE-2023-38545
CVE-2023-38546
CVE-2023-XXXX

SEVERITY
HIGH
HIGH
CRITICAL

`.trivyignore` — Excepciones Documentadas
A veces un CVE no aplica a tu caso (p.ej. vulnerable function nunca llamada). No lo ignores sin
justificar.

# .trivyignore
CVE-2023-38545
CVE-2024-XXXX

# curl: no usamos SOCKS5 proxy, no explotable en nuestro caso
# openssl: función vulnerable no llamada desde nuestra app

Regla: Cada entrada en .trivyignore debe tener comentario con justificación técnica. Se audita en
code review.

Ejecutar el Pipeline Completo
cd /tmp/lab-docker-10-trivy-pipeline
# Primera vez: build + scan (debe pasar)
./pipeline.sh v1.0.0
# Salida esperada:
# >> [1/3] Building image...
# >> Build OK: 45.2MB
# >> [2/3] Running Trivy scan (severity: HIGH,CRITICAL)...
# >> Trivy OK: No hay vulnerabilidades de severidad HIGH,CRITICAL
# >> [3/3] Push a registry (simulado)...
#
PIPELINE COMPLETO - Imagen segura lista para deploy

✅

Forzar un Fallo (Para Probar)
Edita Dockerfile y agrega en la etapa runtime:
RUN apt-get update && apt-get install -y curl && rm -rf /var/lib/apt/lists/*

Vuelve a construir y correr:
docker build -t taskflow-api:vuln-test .
./pipeline.sh vuln-test
#
TRIVY ENCONTRÓ VULNERABILIDADES (severidad >= HIGH,CRITICAL)
# Pipeline DETENIDO. No se hace push.

❌

Trivy detecta CVEs en curl y openssl y falla el pipeline.

Integración en CI/CD Real
### GitHub Actions

# .github/workflows/docker-trivy.yml
name: Docker + Trivy
on: [push]
jobs:
build-scan-push:
runs-on: ubuntu-latest
steps:
- uses: actions/checkout@v4
- name: Build
run: docker build -t myapp:${{ github.sha }} .
- name: Trivy Scan
uses: aquasecurity/trivy-action@master
with:
image-ref: myapp:${{ github.sha }}
severity: HIGH,CRITICAL
exit-code: '1'
- name: Push
if: success()
run: |
docker tag myapp:${{ github.sha }} ghcr.io/${{ github.repository }}:${{ github.sha }}
docker push ghcr.io/${{ github.repository }}:${{ github.sha }}

### GitLab CI
# .gitlab-ci.yml
stages: [build, scan, push]
build:
stage: build
script: docker build -t $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA .
trivy:
stage: scan
image: aquasec/trivy:latest
script:
- trivy image --severity HIGH,CRITICAL --exit-code 1 $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA
push:
stage: push
script:
- docker push $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA
only: [main]

Verificaciones
#Qué compruebaCómo 1Dockerfile multi-stage con builder y runtime grep -q "AS builder"
Dockerfile && grep -q "AS runtime" Dockerfile 2Usuario non-root (UID 1001) docker run --rm
taskflow-api:test id -u = 1001 3HEALTHCHECK presente grep -q HEALTHCHECK Dockerfile 4Build
exitoso y tamaño razonable (< 100 MB) docker images taskflow-api:test --format "{{.Size}}"
5Trivy instalado y funcional trivy --version 6Trivy scan pasa en imagen limpia trivy image -severity HIGH,CRITICAL --exit-code 1 taskflow-api:test exit 0 7Pipeline.sh ejecuta
completo ./pipeline.sh v1.0.0 exit 0 8TRIVY_EXIT_CODE=1 falla con vulnsImagen con curl → Trivy
exit code ≠ 0 9TRIVY_EXIT_CODE=0 no fallaMismo test con EXIT_CODE=0 → exit 0 10.trivyignore
existe test -f .trivyignore

Errores Frecuentes
1. trivy: command not found → El pipeline lo instala automático, pero en CI pre-instalá: curl -sfL
https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b
/usr/local/bin 2. Falsos positivos en base image → Python slim a veces tiene CVEs en librerías

del SO. Usa .trivyignore con justificación o cambia a distroless / chainguard images. 3. Pipeline
muy lento → Trivy descarga DB de vulns la primera vez (~50 MB). En CI, cachea

/root/.cache/trivy . 4. docker push falla en paso 3 → El paso 3 está simulado. Para real: docker
tag taskflow-api:v1.0.0 tu-registry.com/taskflow-api:v1.0.0 && docker push turegistry.com/taskflow-api:v1.0.0 5. Trivy no detecta vulns en mi código → Trivy escanea

dependencias del SO (OS packages) y librerías de lenguaje (pip, npm, maven, etc.). Para
tu código propio, usá SAST (SonarQube, CodeQL, Semgrep).

devops-taskflow · módulo 02 · 10_lab_trivy_security_pipeline

