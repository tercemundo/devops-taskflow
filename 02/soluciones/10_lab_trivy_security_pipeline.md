# Solución — `10_lab_trivy_security_pipeline.sh`

**Script generador:** `02/scripts/10_lab_trivy_security_pipeline.sh`
**Tema:** Pipeline CI/CD completo con Trivy Security Scanning integrado.
Build multi-stage → Trivy scan (falla en HIGH/CRITICAL) → Push condicional.

---

## 0. Generar el escenario

```bash
bash 02/scripts/10_lab_trivy_security_pipeline.sh
cd /tmp/lab-docker-10-trivy-pipeline
ls -la
```

Deja:
- `app.py` / `requirements.txt` — App FastAPI mínima
- `Dockerfile` — Multi-stage, non-root (UID 1001), healthcheck, slim
- `pipeline.sh` — Script de pipeline: build → trivy scan → push
- `.trivyignore` — Archivo para excepciones documentadas

---

## 1. Entender el Dockerfile Multi-Stage (Seguro por Diseño)

```dockerfile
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
USER appuser                    # <--- CLAVE: non-root
EXPOSE 8000
HEALTHCHECK ...                 # <--- CLAVE: observabilidad
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
```

**Puntos de seguridad:**
| Capa | Qué hace | Por qué importa |
|---|---|---|
| `python:3.12-slim` | Base mínima (~120 MB vs ~1 GB full) | Menor superficie de ataque |
| Multi-stage | Compiladores solo en builder | Runtime sin gcc, make, etc. |
| `useradd -u 1001` + `USER appuser` | Corre como non-root | Si hay escape, no es root |
| `HEALTHCHECK` | Verifica `/health` | Kubernetes/Docker detectan fallos |
| `--no-install-recommends` + `rm -rf /var/lib/apt/lists/` | Limpia cache apt | Imagen más chica |

---

## 2. El Pipeline (`pipeline.sh`) — Versión Práctica para Producción

```bash
#!/usr/bin/env bash
set -euo pipefail

IMAGE_NAME="taskflow-api"
TAG="${1:-latest}"
FULL_IMAGE="${IMAGE_NAME}:${TAG}"
TRIVY_SEVERITY="${TRIVY_SEVERITY:-HIGH,CRITICAL}"
TRIVY_EXIT_CODE="${TRIVY_EXIT_CODE:-1}"
TRIVY_IGNORE_UNFIXED="${TRIVY_IGNORE_UNFIXED:-true}"  # true = solo vulns CON FIX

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
```

### Variables de control

| Variable | Default | Qué hace |
|---|---|---|
| `TRIVY_SEVERITY` | `HIGH,CRITICAL` | Qué severidades escanear |
| `TRIVY_EXIT_CODE` | `1` | `1` = falla pipeline si hay vulns; `0` = solo avisa |
| `TRIVY_IGNORE_UNFIXED` | `true` | `true` = `--ignore-unfixed` (solo vulns con fix); `false` = todas |
| `TRIVY_IGNOREFILE` | (auto si existe .trivyignore) | Usa `.trivyignore` para excepciones |

```bash
# Pipeline estándar (recomendado): ignora vulns sin fix + excepciones documentadas
./pipeline.sh v1.0.0

# Estricto: NO ignora unfixed (muestra todo, incl. vulns sin fix en base image)
TRIVY_IGNORE_UNFIXED=false ./pipeline.sh v1.0.0

# Permisivo: solo avisa, no falla
TRIVY_EXIT_CODE=0 ./pipeline.sh v1.0.0

# Solo CRITICAL
TRIVY_SEVERITY=CRITICAL ./pipeline.sh v1.0.0
```

### Por qué `--ignore-unfixed` es la práctica recomendada

| Escenario | Sin `--ignore-unfixed` | Con `--ignore-unfixed` |
|---|---|---|
| Base image (debian) con CVE sin fix | ❌ Falla pipeline (ruido) | ✅ Ignora (no hay fix hoy) |
| Tu dep Python con CVE sin fix | ❌ Falla pipeline | ✅ Ignora (esperas upstream) |
| Tu dep Python con CVE **CON fix** | ✅ Detecta | ✅ Detecta (actionable!) |
| CVE en `.trivyignore` justificado | ✅ Suprimido | ✅ Suprimido |

> **Regla de oro:** Solo falla el pipeline por vulnerabilidades **actionable** (con fix disponible). Las vulns sin fix en base images o deps upstream son ruido operativo; se manejan con rebuilds programados, no bloqueando deploys.

---

## 3. Trivy — Qué escanea y cómo interpretar

```bash
trivy image --severity HIGH,CRITICAL taskflow-api:v1.0.0
```

**Salida típica:**
```
taskflow-api:v1.0.0 (python:3.12-slim)
========================================
Total: 0 (UNKNOWN: 0, LOW: 0, MEDIUM: 0, HIGH: 0, CRITICAL: 0)
```

Si hay vulnerabilidades:
```
taskflow-api:vuln (python:3.12-slim)
========================================
Total: 3 (HIGH: 2, CRITICAL: 1)

LIBRARY      VULNERABILITY     SEVERITY
curl         CVE-2023-38545    HIGH
curl         CVE-2023-38546    HIGH
openssl      CVE-2023-XXXX     CRITICAL
```

---

## 4. `.trivyignore` — Excepciones Documentadas

A veces un CVE no aplica a tu caso (p.ej. vulnerable function nunca llamada). **No lo ignores sin justificar.**

```bash
# .trivyignore
CVE-2023-38545  # curl: no usamos SOCKS5 proxy, no explotable en nuestro caso
CVE-2024-XXXX   # openssl: función vulnerable no llamada desde nuestra app
```

> **Regla:** Cada entrada en `.trivyignore` debe tener comentario con justificación técnica. Se audita en code review.

---

## 5. Ejecutar el Pipeline Completo

```bash
cd /tmp/lab-docker-10-trivy-pipeline

# Primera vez: build + scan (debe pasar)
./pipeline.sh v1.0.0

# Salida esperada:
# >> [1/3] Building image...
# >> Build OK: 45.2MB
# >> [2/3] Running Trivy scan (severity: HIGH,CRITICAL)...
# >> Trivy OK: No hay vulnerabilidades de severidad HIGH,CRITICAL
# >> [3/3] Push a registry (simulado)...
# ✅ PIPELINE COMPLETO - Imagen segura lista para deploy
```

---

## 6. Forzar un Fallo (Para Probar)

Edita `Dockerfile` y agrega en la etapa runtime:
```dockerfile
RUN apt-get update && apt-get install -y curl && rm -rf /var/lib/apt/lists/*
```

Vuelve a construir y correr:
```bash
docker build -t taskflow-api:vuln-test .
./pipeline.sh vuln-test
# ❌ TRIVY ENCONTRÓ VULNERABILIDADES (severidad >= HIGH,CRITICAL)
# Pipeline DETENIDO. No se hace push.
```

Trivy detecta CVEs en `curl` y `openssl` y falla el pipeline.

---

## 7. Integración en CI/CD Real

### GitHub Actions
```yaml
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
```

### GitLab CI
```yaml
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
```

---

## Verificaciones

| # | Qué comprueba | Cómo |
|---|---|---|
| 1 | Dockerfile multi-stage con builder y runtime | `grep -q "AS builder" Dockerfile && grep -q "AS runtime" Dockerfile` |
| 2 | Usuario non-root (UID 1001) | `docker run --rm taskflow-api:test id -u` = 1001 |
| 3 | HEALTHCHECK presente | `grep -q HEALTHCHECK Dockerfile` |
| 4 | Build exitoso y tamaño razonable (< 100 MB) | `docker images taskflow-api:test --format "{{.Size}}"` |
| 5 | Trivy instalado y funcional | `trivy --version` |
| 6 | Trivy scan pasa en imagen limpia | `trivy image --severity HIGH,CRITICAL --exit-code 1 taskflow-api:test` exit 0 |
| 7 | Pipeline.sh ejecuta completo | `./pipeline.sh v1.0.0` exit 0 |
| 8 | TRIVY_EXIT_CODE=1 falla con vulns | Imagen con curl → Trivy exit code ≠ 0 |
| 9 | TRIVY_EXIT_CODE=0 no falla | Mismo test con EXIT_CODE=0 → exit 0 |
| 10 | .trivyignore existe | `test -f .trivyignore` |

---

## Errores Frecuentes

1. **`trivy: command not found`** → El pipeline lo instala automático, pero en CI pre-instalá: `curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin`
2. **Falsos positivos en base image** → Python slim a veces tiene CVEs en librerías del SO. Usa `.trivyignore` con justificación o cambia a `distroless`/`chainguard` images.
3. **Pipeline muy lento** → Trivy descarga DB de vulns la primera vez (~50 MB). En CI, cachea `/root/.cache/trivy`.
4. **`docker push` falla en paso 3** → El paso 3 está simulado. Para real: `docker tag taskflow-api:v1.0.0 tu-registry.com/taskflow-api:v1.0.0 && docker push tu-registry.com/taskflow-api:v1.0.0`
5. **Trivy no detecta vulns en mi código** → Trivy escanea **dependencias del SO (OS packages)** y **librerías de lenguaje (pip, npm, maven, etc.)**. Para tu código propio, usá SAST (SonarQube, CodeQL, Semgrep).

---

## Limpieza

```bash
bash 02/cleanup/10_lab_trivy_security_pipeline.cleanup.sh
```
