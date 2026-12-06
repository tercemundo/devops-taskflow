# Solución — `02_lab_multistage_optimizacion.sh`

**Script generador:** `02/scripts/02_lab_multistage_optimizacion.sh`
**Escenario creado en:** `/tmp/lab-docker-multistage`
**Tema:** Multi-Stage Build, reducción de tamaño de imagen y ejecución como usuario no root.

---

## 1. Generar el escenario

```bash
bash 02/scripts/02_lab_multistage_optimizacion.sh
cd /tmp/lab-docker-multistage
ls -la        # app.py, requirements.txt, Dockerfile.bad
```

---

## 2. Paso 1 — construir la imagen "mala"

```bash
docker build -f Dockerfile.bad -t taskflow-api:bad .
```

Problemas del `Dockerfile.bad`:

```dockerfile
FROM python:3.12            # imagen full (~1 GB): gcc, headers, curl, man, git...
WORKDIR /app
COPY . .                    # copia TODO sin .dockerignore
RUN pip install -r requirements.txt   # sin --no-cache-dir → cache de pip dentro de la capa
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
# (corre como root: usuario 0)
```

```bash
docker images --format '{{.Repository}}:{{.Tag}}\t{{.Size}}' | grep taskflow-api
```

> Salida esperada: **`taskflow-api:bad` ~1.0–1.3 GB**.

---

## 3. Paso 2 — crear `Dockerfile.good` (Multi-Stage)

```bash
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
```

Y un `.dockerignore` mínimo (buena práctica adicional):

```bash
printf 'Dockerfile.bad\nDockerfile.good\n*.md\n__pycache__/\n' > .dockerignore
```

---

## 4. Paso 3 — construir la imagen "buena"

```bash
docker build -f Dockerfile.good -t taskflow-api:good .
```

Salida clave:

```
 => [builder 4/4] RUN pip install --no-cache-dir -r requirements.txt   (capa del builder)
 => [stage-1 2/5] RUN useradd --uid 1001 ...                            (comienza la etapa final)
 => DONE
```

El **builder entero** (incluido `gcc`, `apt` cache y el `pip cache`) queda en el
intermedio y se descarta: en la imagen final **no hay** `gcc`.

---

## 5. Paso 4 — comparar tamaños

```bash
docker images --format 'table {{.Repository}}:{{.Tag}}\t{{.Size}}' | grep taskflow-api
```

```
REPOSITORY:TAG        SIZE
taskflow-api:bad      1.05GB     ← aproximado
taskflow-api:good     150MB      ← aproximado (python:3.12-slim + venv)
```

Comparación de capas y de lo que hay adentro:

```bash
docker history taskflow-api:bad  --human --format 'table {{.Size}}\t{{.CreatedBy}}' | head -15
docker history taskflow-api:good --human --format 'table {{.Size}}\t{{.CreatedBy}}' | head -15

# ¿gcc quedó en la final?
docker run --rm taskflow-api:good which gcc || echo "OK: sin gcc en la imagen final"
docker run --rm taskflow-api:good sh -c 'id && python -c "import fastapi,uvicorn;print(fastapi.__version__)"'
```

---

## 6. Paso 5 — verificar seguridad (non-root)

```bash
docker run --rm taskflow-api:good id
```

```
uid=1001(appuser) gid=1001(appuser) groups=1001(appuser)
```

Verificaciones extra que conviene hacer:

```bash
docker inspect taskflow-api:good --format 'User={{.Config.User}}'
# → User=1001

# el proceso dentro del contenedor NO debe ser root
docker run -d --name api-good taskflow-api:good
docker exec api-good ps -o pid,user,comm
docker exec api-good sh -c 'id -u'      # → 1001

# funciona de verdad?
curl -s http://localhost:8000/ ; echo
# → {"service":"taskflow-api","optimized":true}

# intento de escritura en zonas prohibidas (debe fallar)
docker exec api-good sh -c 'touch /etc/hack' || echo "OK: sin permisos de escritura"
```

---

## 7. Comparación lado a lado

| Métrica | `taskflow-api:bad` | `taskflow-api:good` |
|---|---|---|
| Tamaño | ~1.05 GB | ~150 MB |
| Usuario | `root (0)` | `1001 (appuser)` |
| Compiladores (`gcc`) | Sí | No |
| `pip` cache dentro de la capa | Sí | No (`--no-cache-dir`) |
| Capas duplicadas | `COPY . .` amplío | Solo `app.py` + venv |
| Superficie de ataque | Alta | Baja |

```bash
docker scout quickview taskflow-api:bad 2>/dev/null || true   # si tenés docker scout
```

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `ERROR: failed to solve: gcc: not found` en etapa 2 | Instalaste `gcc` en la etapa final | Instalalo solo en el `builder` |
| `permission denied` al escribir en `/app` | `USER 1001` + directorio creado por root | `COPY --chown=1001:1001` o `mkdir` con `chown` en la etapa 2 |
| `ModuleNotFoundError: fastapi` | El venv no está en el `PATH` o no se copió | `COPY --from=builder /opt/venv /opt/venv` + `ENV PATH=...` |
| El tamaño no bajó | No usaste `AS builder` / `COPY --from` | Revisá que haya 2 `FROM` y que la final copie solo el venv |
| Mismo tamaño que antes | Caché de build desactualizada | `docker build --no-cache -f Dockerfile.good -t taskflow-api:good .` |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/02_lab_multistage_optimizacion.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 02_lab_multistage_optimizacion
```

## 9. Limpieza

```bash
docker rm -f api-good 2>/dev/null || true
docker rmi taskflow-api:bad taskflow-api:good
cd /
rm -rf /tmp/lab-docker-multistage
```
