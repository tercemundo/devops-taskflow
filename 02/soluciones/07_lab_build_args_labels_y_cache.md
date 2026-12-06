# Solución — `07_lab_build_args_labels_y_cache.sh`

**Script generador:** `02/scripts/07_lab_build_args_labels_y_cache.sh`
**Escenario creado en:** `/tmp/lab-docker-buildargs`
**Respuesta ejecutable:** `02/soluciones/07_lab_build_args_labels_y_cache.answers.sh`
**Tema:** `ARG` vs `ENV`, `LABEL`, caché de capas y orden óptimo de un `Dockerfile`.

---

## 1. Build inicial y caché

```bash
cd /tmp/lab-docker-buildargs
docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app
docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app
# la segunda corrida marca CACHED en todas las capas
```

Tocando **sólo el código** (no `requirements.txt`), la capa de `pip install` sigue cacheada:

```bash
touch app/greeting.py
docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app
```

> **Clave:** el `COPY requirements.txt` va **antes** del `COPY` del código porque las
> dependencias cambian menos. Si una capa cambia, se invalidan todas las siguientes.

---

## 2. `ARG`: valores en tiempo de build

```bash
docker build \
  --build-arg APP_VERSION=1.2.3 \
  --build-arg BUILD_DATE="$(date -u +%FT%TZ)" \
  -t tf-lab-build:1.2.3 -f app/Dockerfile app
```

`ARG` existe **sólo durante el build** (no queda en el entorno del contenedor).
`BASE_IMAGE` permite parametrizar la imagen base:
`docker build --build-arg BASE_IMAGE=python:3.11-slim ...`

## 3. `ENV` y `LABEL`: lo que sí persiste

```bash
docker inspect --format '{{json .Config.Labels}}' tf-lab-build:1.2.3 | python3 -m json.tool
docker inspect --format '{{json .Config.Env}}'    tf-lab-build:1.2.3 | python3 -m json.tool
docker run --rm tf-lab-build:1.2.3
#   APP_VERSION  = 1.2.3
#   APP_BUILT_AT = 2026-...
```

- `ENV APP_VERSION=${APP_VERSION}` "promueve" el `ARG` a variable de entorno persistente.
- `LABEL tf.lab.version=...` deja metadatos consultables sin correr la imagen.

## 4. Historial y build sin caché

```bash
docker history tf-lab-build:1.2.3 --format 'table {{.Size}}\t{{.CreatedBy}}'
time docker build --no-cache -t tf-lab-build:nocache -f app/Dockerfile app
```

Buenas prácticas aplicadas: dependencias antes que el código, `pip --no-cache-dir`,
y `.dockerignore` para achicar el contexto:

```bash
printf 'app/__pycache__/\n*.md\n.git\n' > .dockerignore
```

## 5. Verificación automática

```bash
bash 02/soluciones/07_lab_build_args_labels_y_cache.answers.sh
```

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/07_lab_build_args_labels_y_cache.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 07_lab_build_args_labels_y_cache
```

## 6. Limpieza

```bash
bash 02/cleanup/07_lab_build_args_labels_y_cache.cleanup.sh
```
