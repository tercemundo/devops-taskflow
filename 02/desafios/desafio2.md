MÓDULO 02 · DOCKER & COMPOSE

Optimizacion Multi-Stage y Seguridad NonRoot
Desafío · 02_lab_multistage_optimizacion

Objetivo
Resolver el ejercicio Optimizacion Multi-Stage y Seguridad Non-Root del módulo 02. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-multistage

Imágenes

python:3.12

Consigna
1. Construye la imagen pesada: docker build -f Dockerfile.bad -t taskflow-api:bad .
2. Crea 'Dockerfile.good' usando Multi-Stage Build:
Etapa 1 (builder): python:3.12-slim, instala gcc y compila dependencias en /opt/venv.
Etapa 2 (runtime): python:3.12-slim limpio, crea usuario 'appuser' (UID 1001), copia /opt/venv y
app.py, y ejecuta con USER 1001.

3. Construye: docker build -f Dockerfile.good -t taskflow-api:good .
4. Compara tamaños con: docker images | grep taskflow-api
5. Verifica seguridad: docker run --rm taskflow-api:good id (debe mostrar uid=1001).
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — construir la imagen "mala"
docker build -f Dockerfile.bad -t taskflow-api:bad .

Problemas del Dockerfile.bad :
FROM python:3.12
# imagen full (~1 GB): gcc, headers, curl, man, git...
WORKDIR /app
COPY . .
# copia TODO sin .dockerignore
RUN pip install -r requirements.txt
# sin --no-cache-dir → cache de pip dentro de la capa
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
# (corre como root: usuario 0)

docker images --format '{{.Repository}}:{{.Tag}}\t{{.Size}}' | grep taskflow-api

Salida esperada: taskflow-api:bad ~1.0–1.3 GB.

Paso 2 — crear `Dockerfile.good` (Multi-Stage)
cat > Dockerfile.good <<'EOF'
# ============================================================
# ETAPA 1 (builder): acá se compilan las dependencias
# ============================================================
FROM python:3.12-slim AS builder
WORKDIR /build
# gcc solo acá: se descarta al terminar la etapa
RUN apt-get update \
&& apt-get install -y --no-install-recommends gcc libffi-dev \
&& rm -rf /var/lib/apt/lists/*
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
# ============================================================
# ETAPA 2 (runtime): imagen final mínima y non-root
# ============================================================
FROM python:3.12-slim
# usuario no root con UID 1001 (fijo, no aleatorio)
RUN useradd --uid 1001 --create-home --shell /usr/sbin/nologin appuser
WORKDIR /app
# sólo lo que sirve: el venv ya instalado y el código
COPY --from=builder /opt/venv /opt/venv
COPY app.py .
ENV PATH="/opt/venv/bin:$PATH" \
PYTHONUNBUFFERED=1 \
PYTHONDONTWRITEBYTECODE=1
USER 1001
EXPOSE 8000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
EOF

Y un .dockerignore mínimo (buena práctica adicional):
printf 'Dockerfile.bad\nDockerfile.good\n*.md\n__pycache__/\n' > .dockerignore

Paso 3 — construir la imagen "buena"
docker build -f Dockerfile.good -t taskflow-api:good .

Salida clave:
=> [builder 4/4] RUN pip install --no-cache-dir -r requirements.txt
=> [stage-1 2/5] RUN useradd --uid 1001 ...
=> DONE

(capa del builder)
(comienza la etapa final)

El builder entero (incluido gcc , apt cache y el pip cache ) queda en el intermedio y se descarta:
en la imagen final no hay gcc .

Paso 4 — comparar tamaños
docker images --format 'table {{.Repository}}:{{.Tag}}\t{{.Size}}' | grep taskflow-api

REPOSITORY:TAG
taskflow-api:bad
taskflow-api:good

SIZE
1.05GB
150MB

← aproximado
← aproximado (python:3.12-slim + venv)

Comparación de capas y de lo que hay adentro:
docker history taskflow-api:bad --human --format 'table {{.Size}}\t{{.CreatedBy}}' | head -15
docker history taskflow-api:good --human --format 'table {{.Size}}\t{{.CreatedBy}}' | head -15
# ¿gcc quedó en la final?
docker run --rm taskflow-api:good which gcc || echo "OK: sin gcc en la imagen final"
docker run --rm taskflow-api:good sh -c 'id && python -c "import
fastapi,uvicorn;print(fastapi.__version__)"'

Paso 5 — verificar seguridad (non-root)
docker run --rm taskflow-api:good id

uid=1001(appuser) gid=1001(appuser) groups=1001(appuser)

Verificaciones extra que conviene hacer:
docker inspect taskflow-api:good --format 'User={{.Config.User}}'
# → User=1001
# el proceso dentro del contenedor NO debe ser root
docker run -d --name api-good taskflow-api:good
docker exec api-good ps -o pid,user,comm
docker exec api-good sh -c 'id -u'
# → 1001
# funciona de verdad?
curl -s http://localhost:8000/ ; echo
# → {"service":"taskflow-api","optimized":true}
# intento de escritura en zonas prohibidas (debe fallar)
docker exec api-good sh -c 'touch /etc/hack' || echo "OK: sin permisos de escritura"

Comparación lado a lado
Métrica taskflow-api:bad taskflow-api:good Tamaño~1.05 GB~150 MB Usuario root (0) 1001
(appuser) Compiladores ( gcc )SíNo pip cache dentro de la capaSíNo ( --no-cache-dir ) Capas
duplicadas COPY . . amplíoSolo app.py + venv Superficie de ataqueAltaBaja
docker scout quickview taskflow-api:bad 2>/dev/null || true

# si tenés docker scout

Errores comunes
ProblemaCausaSolución ERROR: failed to solve: gcc: not found en etapa 2Instalaste gcc en la
etapa finalInstalalo solo en el builder permission denied al escribir en /app USER 1001 + directorio
creado por root COPY --chown=1001:1001 o mkdir con chown en la etapa 2 ModuleNotFoundError:
fastapi El venv no está en el PATH o no se copió COPY --from=builder /opt/venv /opt/venv + ENV
PATH=... El tamaño no bajóNo usaste AS builder / COPY --from Revisá que haya 2 FROM y que la
final copie solo el venv Mismo tamaño que antesCaché de build desactualizada docker build --nocache -f Dockerfile.good -t taskflow-api:good .

devops-taskflow · módulo 02 · 02_lab_multistage_optimizacion

