#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 07: ARG/ENV, LABEL y caché de capas
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/07_lab_build_args_labels_y_cache.answers.sh
# Crea imágenes tf-lab-build:* (las borra su .cleanup.sh)
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/07_lab_build_args_labels_y_cache.sh"
WORK_DIR="/tmp/lab-docker-buildargs"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/app/Dockerfile" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — build inicial (valores por defecto)"
docker build -t tf-lab-build:base -f app/Dockerfile app >/tmp/tf-build1.log 2>&1 \
  || { tail -20 /tmp/tf-build1.log; die "falló el build inicial"; }
echo "  imagen: $(docker images --format '{{.Repository}}:{{.Tag}}  {{.Size}}' tf-lab-build | head -1)"

step "Paso 2 — reconstruir sin cambios: DEBE usar la caché"
OUT2=$(docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app 2>&1 || true)
CACHED2=$(printf '%s' "$OUT2" | grep -c 'CACHED' || true)
echo "  capas CACHED en la reconstrucción: $CACHED2"

step "Paso 3 — tocá SOLO el código: la capa de pip debe seguir cacheada"
touch app/greeting.py
OUT3=$(docker build --progress=plain -t tf-lab-build:base -f app/Dockerfile app 2>&1 || true)
CACHED3=$(printf '%s' "$OUT3" | grep -c 'CACHED' || true)
echo "  capas CACHED después de tocar greeting.py: $CACHED3"
printf '%s' "$OUT3" | grep -E 'RUN.*pip install' -A0 | head -1 || true
printf '%s' "$OUT3" | grep -B1 'CACHED' | grep -E 'COPY requirements' | head -1 || true

step "Paso 4 — build con --build-arg"
docker build \
  --build-arg APP_VERSION=1.2.3 \
  --build-arg BUILD_DATE="$(date -u +%FT%TZ)" \
  -t tf-lab-build:1.2.3 -f app/Dockerfile app >/tmp/tf-build4.log 2>&1 \
  || { tail -20 /tmp/tf-build4.log; die "falló el build con build-args"; }

step "Paso 5 — verificación en LABEL y ENV"
echo "  Labels:"
docker inspect --format '{{json .Config.Labels}}' tf-lab-build:1.2.3 | python3 -m json.tool | sed 's/^/    /'
echo "  Env:"
docker inspect --format '{{json .Config.Env}}' tf-lab-build:1.2.3 | python3 -m json.tool | sed 's/^/    /'
echo "  Salida del contenedor:"
docker run --rm tf-lab-build:1.2.3

step "Paso 6 — historial de capas"
docker history tf-lab-build:1.2.3 --format '  {{.Size}}  {{.CreatedBy}}' | cut -c1-110

step "Paso 7 — build SIN cache (comparación)"
START=$(date +%s)
OUT7=$(docker build --no-cache -t tf-lab-build:nocache -f app/Dockerfile app 2>&1) || { echo "$OUT7" | tail -10; die "falló --no-cache"; }
echo "  build --no-cache tardó $(( $(date +%s) - START ))s"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el rebuild sin cambios usó caché (>=3 capas CACHED)" '[[ "$CACHED2" -ge 3 ]]'
check "tocar el código conservó al menos 2 capas cacheadas"  '[[ "$CACHED3" -ge 2 ]]'
check "LABEL tf.lab.version=1.2.3"        'docker inspect --format "{{index .Config.Labels \"tf.lab.version\"}}" tf-lab-build:1.2.3 | grep 1.2.3 >/dev/null'
check "ENV APP_VERSION=1.2.3"             'docker inspect --format "{{range .Config.Env}}{{println .}}{{end}}" tf-lab-build:1.2.3 | grep "^APP_VERSION=1.2.3$" >/dev/null'
check "el proceso ve APP_VERSION"         'docker run --rm tf-lab-build:1.2.3 | grep "APP_VERSION  = 1.2.3" >/dev/null'
check "la ARG BASE_IMAGE NO queda en la imagen" '! docker inspect --format "{{range .Config.Env}}{{println .}}{{end}}" tf-lab-build:1.2.3 | grep BASE_IMAGE >/dev/null'
check "existe la imagen sin cache"        'docker image inspect tf-lab-build:nocache >/dev/null 2>&1'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
