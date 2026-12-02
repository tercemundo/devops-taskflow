#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03: registry:2 local con Gitea Actions
#
# Por defecto: sólo checks estáticos; no ejecuta Docker ni consulta la red.
# RUN_GITEA_LIVE=1 habilita build local, registry propio, tag único, push/pull
# y smoke test. No usa credenciales ni toca Gitea Container Registry.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/06_cicd/03_lab_docker_build_y_push_ghcr.sh"
WORK_DIR="/tmp/lab-cicd-ghcr"
WORKFLOW="$WORK_DIR/.gitea/workflows/registry-local.yml"
OWNER="03_lab_docker_build_y_push_ghcr"
LOCAL_IMAGE="taskflow-cicd-registry:local"
REGISTRY_CONTAINER="taskflow-cicd-registry"
SMOKE_CONTAINER="tf-cicd-registry-smoke"
NETWORK="taskflow-gitea-actions-net"
REPOSITORY="taskflow-cicd-lab"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
LIVE_IMAGES="$WORK_DIR/.live-images"
SMOKE_CREATED=0

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "falta el comando requerido: $1"; }

container_has_owner() {
  [[ "$(docker container inspect "$1" \
    --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)" == "$OWNER" ]]
}

image_has_owner() {
  [[ "$(docker image inspect "$1" \
    --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)" == "$OWNER" ]]
}

cleanup_smoke() {
  if [[ "$SMOKE_CREATED" == "1" ]] \
    && docker container inspect "$SMOKE_CONTAINER" >/dev/null 2>&1; then
    if container_has_owner "$SMOKE_CONTAINER"; then
      docker rm -f "$SMOKE_CONTAINER" >/dev/null 2>&1 || true
    fi
  fi
  SMOKE_CREATED=0
}

finish() {
  status=$?
  trap - EXIT
  if command -v docker >/dev/null 2>&1; then
    cleanup_smoke
  fi
  exit "$status"
}
trap finish EXIT

case "$RUN_GITEA_LIVE" in
  0|1) ;;
  *) die "RUN_GITEA_LIVE sólo admite 0 (checks) o 1 (registry local real)" ;;
esac

if [[ ! -f "$WORK_DIR/Dockerfile" || ! -f "$WORKFLOW" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  [[ -f "$SETUP" ]] || die "no existe el generador: $SETUP"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"
mkdir -p state
chmod 700 state

step "Paso 1 — checks estáticos del escenario Gitea + registry local"
fail=0
check() {
  local description="$1"
  shift
  if "$@"; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s\n' "$description"
    fail=1
  fi
}
check "workflow en .gitea/workflows" test -f "$WORKFLOW"
check "checkout integrado" grep -Fq 'uses: builtin:checkout' "$WORKFLOW"
check "selector ubuntu-latest" grep -Fq 'runs-on: ubuntu-latest' "$WORKFLOW"
check "red del namespace runner DinD" grep -Fq -- '--network host' "$WORKFLOW"
check "destino interno registry:5000" grep -Fq 'registry:5000/taskflow-cicd-lab:run-' "$WORKFLOW"
check "tag único por run e intento" grep -Fq '${{ gitea.run_id }}-${{ gitea.run_attempt }}' "$WORKFLOW"
check "push explícito" grep -Fq 'docker push "$IMAGE_REF"' "$WORKFLOW"
check "pull posterior a quitar el tag" grep -Fq 'docker pull "$IMAGE_REF"' "$WORKFLOW"
check "permiso mínimo contents: read" grep -Eq '^[[:space:]]+contents:[[:space:]]+read$' "$WORKFLOW"
check "workflow manual" grep -Eq '^[[:space:]]+workflow_dispatch:' "$WORKFLOW"
check "ejemplo acotado para DinD" grep -Fq '"registry:5000"' "$WORK_DIR/dind-daemon.example.json"
if grep -Eq 'uses:[[:space:]]+(actions/|docker/|https://github\.com)' "$WORKFLOW"; then
  printf '    \033[31mFALLA:\033[0m hay una acción externa\n'
  fail=1
else
  ok "sin acciones externas de GitHub/Docker"
fi
if sed 's/ubuntu-latest//g' "$WORKFLOW" \
  | grep -Eq 'docker[[:space:]]+(build|tag|push|pull)[^[:cntrl:]]*:latest([[:space:]]|$)'; then
  printf '    \033[31mFALLA:\033[0m se encontró el tag latest\n'
  fail=1
else
  ok "sin tag latest"
fi
[[ "$fail" -eq 0 ]] || die "fallaron los checks estáticos"

if [[ "$RUN_GITEA_LIVE" == "0" ]]; then
  step "Resultado local (modo seguro por defecto)"
  ok "checks completados; NO se ejecutó Docker, no hubo push/pull ni consultas a Gitea"
  echo "  Para el ejercicio real en el registry aislado usá RUN_GITEA_LIVE=1."
  exit 0
fi

# ---------------------------------------------------------------------------
# A partir de aquí se crean recursos Docker propios, sólo por opt-in explícito.
# No se carga gitea.env: este registry independiente no necesita credenciales.
# ---------------------------------------------------------------------------
step "Paso 2 — prevalidación del modo live y recursos propios"
for command_name in python3 docker curl; do
  need_cmd "$command_name"
done
docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"
docker network inspect "$NETWORK" >/dev/null 2>&1 \
  || die "falta la red existente $NETWORK; no se crea ni modifica ninguna red"

if docker image inspect "$LOCAL_IMAGE" >/dev/null 2>&1; then
  image_has_owner "$LOCAL_IMAGE" \
    || die "$LOCAL_IMAGE existe sin la etiqueta del lab; no se sobrescribe"
fi
if docker container inspect "$SMOKE_CONTAINER" >/dev/null 2>&1; then
  container_has_owner "$SMOKE_CONTAINER" \
    || die "$SMOKE_CONTAINER existe y no pertenece al lab"
  docker rm -f "$SMOKE_CONTAINER" >/dev/null
fi
if docker container inspect "$REGISTRY_CONTAINER" >/dev/null 2>&1; then
  container_has_owner "$REGISTRY_CONTAINER" \
    || die "$REGISTRY_CONTAINER existe sin la guarda del lab; no se toca"
fi
ok "Docker y red disponibles; no se reemplazan recursos ajenos"

step "Paso 3 — tests unitarios sin dependencias externas"
python3 -m unittest discover -v
UNIT_OK=1

step "Paso 4 — registry:2 propio en puerto 5000 y alias registry"
if docker container inspect "$REGISTRY_CONTAINER" >/dev/null 2>&1; then
  [[ "$(docker container inspect "$REGISTRY_CONTAINER" --format '{{.State.Running}}')" == "true" ]] \
    || docker start "$REGISTRY_CONTAINER" >/dev/null
  ok "se reutiliza el registry propio existente"
else
  docker run -d \
    --name "$REGISTRY_CONTAINER" \
    --label "taskflow.lab=$OWNER" \
    --network "$NETWORK" \
    --network-alias registry \
    --publish 127.0.0.1:5000:5000 \
    registry:2 >/dev/null
  printf '%s\n' "$REGISTRY_CONTAINER" > "$WORK_DIR/state/registry-container"
  ok "registry:2 iniciado sin auth, aislado y publicado sólo en loopback"
fi

# Incluso al reutilizar un contenedor propio, su topología debe ser la esperada.
docker container inspect "$REGISTRY_CONTAINER" | python3 -c '
import json
import sys
container = json.load(sys.stdin)[0]
networks = container.get("NetworkSettings", {}).get("Networks", {})
network = networks.get("taskflow-gitea-actions-net", {})
assert "registry" in (network.get("Aliases") or []), "falta alias registry"
binding = container.get("HostConfig", {}).get("PortBindings", {}).get("5000/tcp", [])
assert any(
    item.get("HostIp") == "127.0.0.1" and item.get("HostPort") == "5000"
    for item in binding
), "el puerto 5000 no está publicado sólo en loopback"
'

REGISTRY_READY=0
for (( attempt = 1; attempt <= 20; attempt++ )); do
  if curl -fsS --connect-timeout 2 --max-time 4 \
    http://127.0.0.1:5000/v2/ >/dev/null 2>&1; then
    REGISTRY_READY=1
    break
  fi
  sleep 1
done
[[ "$REGISTRY_READY" == "1" ]] || die "el registry local no respondió en /v2/"
ok "API /v2/ disponible; no hay usuarios, tokens ni acceso externo"

step "Paso 5 — build local y tag único"
docker build --label "taskflow.lab=$OWNER" --tag "$LOCAL_IMAGE" .
BUILD_OK=1
IMAGE_USER="$(docker image inspect "$LOCAL_IMAGE" --format '{{.Config.User}}')"
[[ "$IMAGE_USER" == "10001:10001" ]] \
  || die "la imagen ejecuta como '$IMAGE_USER' en vez de 10001:10001"
image_has_owner "$LOCAL_IMAGE" || die "falta la guarda de propiedad en la imagen"
UNIQUE_TAG="lab-$(date -u +%Y%m%dT%H%M%SZ)-$$"
REMOTE_REF="127.0.0.1:5000/$REPOSITORY:$UNIQUE_TAG"
[[ "$REMOTE_REF" != *:latest ]] || die "tag inválido"
if docker image inspect "$REMOTE_REF" >/dev/null 2>&1; then
  die "la referencia única ya existe; no se sobrescribe: $REMOTE_REF"
fi
# Se registra antes del push: cleanup sólo quitará esta referencia LOCAL.
printf '%s\n' "$REMOTE_REF" >> "$LIVE_IMAGES"
docker tag "$LOCAL_IMAGE" "$REMOTE_REF"
ok "imagen no root construida y tag único preparado: $REMOTE_REF"

step "Paso 6 — push y pull reales contra el registry local"
docker push "$REMOTE_REF"
PUSH_OK=1
curl -fsS --connect-timeout 2 --max-time 10 \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
  "http://127.0.0.1:5000/v2/$REPOSITORY/manifests/$UNIQUE_TAG" \
  > "$WORK_DIR/state/manifest-$UNIQUE_TAG.json"
python3 - "$WORK_DIR/state/manifest-$UNIQUE_TAG.json" <<'PY'
import json, sys
manifest = json.load(open(sys.argv[1], encoding="utf-8"))
assert manifest.get("schemaVersion") == 2, "manifiesto OCI/Docker inválido"
print("    OK: manifiesto OCI schemaVersion=2 confirmado por la API del registry")
PY
docker image rm "$REMOTE_REF" >/dev/null
docker pull "$REMOTE_REF"
PULL_OK=1
image_has_owner "$REMOTE_REF" || die "la imagen recuperada perdió la guarda del lab"
curl -fsS --connect-timeout 2 --max-time 10 \
  http://127.0.0.1:5000/v2/_catalog > "$WORK_DIR/state/catalog.json"
python3 - "$WORK_DIR/state/catalog.json" "$REPOSITORY" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    catalog = json.load(stream)
assert sys.argv[2] in catalog.get("repositories", []), "falta el repositorio en _catalog"
print("    OK: push/pull y _catalog confirman el repositorio local")
PY

step "Paso 7 — smoke test de la imagen recuperada"
SMOKE_ID="$(docker run -d \
  --name "$SMOKE_CONTAINER" \
  --label "taskflow.lab=$OWNER" \
  --publish 127.0.0.1::8000 \
  "$REMOTE_REF")"
SMOKE_CREATED=1
BINDING="$(docker port "$SMOKE_CONTAINER" 8000/tcp | head -n 1)"
HOST_PORT="${BINDING##*:}"
[[ "$HOST_PORT" =~ ^[0-9]+$ ]] || die "Docker no asignó un puerto local válido"
SMOKE_BODY=""
for (( attempt = 1; attempt <= 30; attempt++ )); do
  if SMOKE_BODY="$(curl -fsS --connect-timeout 1 --max-time 2 \
    "http://127.0.0.1:$HOST_PORT/healthz" 2>/dev/null)"; then
    break
  fi
  sleep 1
done
[[ -n "$SMOKE_BODY" ]] || die "la imagen recuperada no respondió en /healthz"
python3 -c \
  'import json,sys; p=json.load(sys.stdin); assert p == {"status":"ok","registry":"local"}' \
  <<<"$SMOKE_BODY"
SMOKE_OK=1
ok "smoke HTTP correcto desde el tag recuperado (contenedor ${SMOKE_ID:0:12})"
cleanup_smoke

step "Verificaciones"
fail=0
check_eq() {
  local description="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s (esperado=%s, actual=%s)\n' \
      "$description" "$expected" "$actual"
    fail=1
  fi
}
check_eq "tests unitarios" "$UNIT_OK" "1"
check_eq "build local" "$BUILD_OK" "1"
check_eq "push local" "$PUSH_OK" "1"
check_eq "pull local" "$PULL_OK" "1"
check_eq "smoke de la imagen recuperada" "$SMOKE_OK" "1"
check_eq "contenedor de smoke eliminado" \
  "$([[ ! "$(docker ps -aq --filter name=^/${SMOKE_CONTAINER}$)" ]] && echo 1 || echo 0)" "1"
[[ "$fail" -eq 0 ]] || die "hay verificaciones fallidas"

warn "registry:2 sigue sin auth/TLS: no lo expongas fuera de este laboratorio"
ok "resultado: build + tag único + push + pull + smoke completados"
echo "  Imagen local/publicada: $REMOTE_REF"
echo "  Cleanup: bash cleanup/06_cicd/03_lab_docker_build_y_push_ghcr.cleanup.sh"
echo "  No se tocó Gitea Container Registry, ningún runner ni la red Docker."
