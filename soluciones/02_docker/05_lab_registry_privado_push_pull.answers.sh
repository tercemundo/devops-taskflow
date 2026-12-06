#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 05: registro privado + push/pull de imagen propia
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/05_lab_registry_privado_push_pull.answers.sh
# Recursos que crea: contenedor tf-lab-registry, volumen tf-lab-registry-data,
# imágenes tf-lab-api:* y localhost:5000/tf-lab-api:* , contenedor tf-lab-api-run.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/05_lab_registry_privado_push_pull.sh"
WORK_DIR="/tmp/lab-docker-registry"
REG=localhost:5000

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/app/Dockerfile" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — levantar el registro privado registry:2 en :5000"
docker rm -f tf-lab-registry >/dev/null 2>&1 || true
docker volume create tf-lab-registry-data >/dev/null
docker run -d --name tf-lab-registry \
  -p 5000:5000 \
  -v tf-lab-registry-data:/var/lib/registry \
  registry:2 >/dev/null

for i in $(seq 1 30); do
  if curl -sf "http://localhost:5000/v2/_catalog" >/dev/null 2>&1; then break; fi
  sleep 1
done
curl -sf "http://localhost:5000/v2/_catalog" >/dev/null || die "el registro no respondió en :5000"
echo "  catálogo inicial: $(curl -s http://localhost:5000/v2/_catalog)"

step "Paso 2 — construir la imagen propia desde Dockerfile"
docker build -q -t tf-lab-api:1.0 -f app/Dockerfile app
docker images --format '  {{.Repository}}:{{.Tag}}  {{.Size}}' | grep tf-lab-api

step "Paso 3 — tagear y hacer push al registro"
docker tag tf-lab-api:1.0 "$REG/tf-lab-api:v1"
docker push "$REG/tf-lab-api:v1"
echo "  catálogo: $(curl -s http://localhost:5000/v2/_catalog)"
echo "  etiquetas: $(curl -s http://localhost:5000/v2/tf-lab-api/tags/list)"

step "Paso 4 — 'perder' la imagen local y recuperarla con pull"
docker rmi tf-lab-api:1.0 "$REG/tf-lab-api:v1" >/dev/null
if docker image inspect tf-lab-api:1.0 >/dev/null 2>&1; then
  echo "    AVISO: la imagen local sigue ahí"
else
  ok "sin rastro local de la imagen"
fi
docker pull "$REG/tf-lab-api:v1"

step "Paso 5 — ejecutar la imagen bajada del registro"
docker rm -f tf-lab-api-run >/dev/null 2>&1 || true
docker run -d --name tf-lab-api-run -p 18080:8000 "$REG/tf-lab-api:v1" >/dev/null
for i in $(seq 1 20); do
  if curl -sf http://localhost:18080/ >/dev/null 2>&1; then break; fi
  sleep 1
done
echo "  respuesta: $(curl -s http://localhost:18080/)"

step "Paso 6 — digest (identificador inmutable del contenido)"
docker images --digests | grep tf-lab-api
DIGEST=$(docker inspect --format '{{index .RepoDigests 0}}' "$REG/tf-lab-api:v1")
echo "  RepoDigest: $DIGEST"
echo "  repositorio real en disco: $(docker volume inspect tf-lab-registry-data --format '{{.Mountpoint}}')"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el registro responde en :5000"                'curl -sf http://localhost:5000/v2/_catalog >/dev/null'
check "el catálogo contiene tf-lab-api"              'curl -s http://localhost:5000/v2/_catalog | grep tf-lab-api >/dev/null'
check "la API tiene la etiqueta v1"                  'curl -s http://localhost:5000/v2/tf-lab-api/tags/list | grep "v1" >/dev/null'
check "la imagen se bajó con pull"                   'docker image inspect '"$REG"'/tf-lab-api:v1 >/dev/null 2>&1'
check "el contenedor responde en :18080"              'curl -sf http://localhost:18080/ | grep tf-lab-api >/dev/null'
check "hay RepoDigest calculado"                     '[[ "$DIGEST" == *sha256:* ]]'
check "el registro persistió la imagen en su volumen" 'docker exec tf-lab-registry sh -c "test -n \"\$(ls -A /var/lib/registry/docker/registry/v2/repositories)\""'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
