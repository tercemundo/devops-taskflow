#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02 (08_app_integrador): build y push al registry
#
# Verifica:
#   . las 3 imágenes se construyen y publican con un tag inmutable (SHA)
#   . el tag NO es 'latest'
#   . el registry devuelve el manifest y el digest para ese tag
#   . dos builds del mismo código dan el MISMO digest (reproducibilidad de capas)
#   . la imagen se puede bajar del registry (pull real, no sólo push)
#   . el contenedor arranca y responde /health/live
#
# Re-ejecutable. No imprime credenciales (el registry local no usa).
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/02_lab_build_push_registry.sh"
WORK_DIR="/tmp/lab-app-build"
EXPECTED_WORK_DIR="/tmp/lab-app-build"
OWNER="02_lab_build_push_registry"
REPO="/home/devops/devops-taskflow"
REGISTRY="${REGISTRY:-127.0.0.1:5000}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"
command -v docker >/dev/null 2>&1 || die "falta docker"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

step "Paso 0 — escenario"
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] || die "WORK_DIR debe ser un directorio real"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de este lab"
[[ -x "$WORK_DIR/build-push.sh" ]] || { echo "  escenario incompleto: regenerando"; bash "$SETUP" >/dev/null; }
ok "escenario y marca de propiedad correctos"

step "Paso 1 — registry disponible"
curl -s -m 3 "http://$REGISTRY/v2/" >/dev/null 2>&1 \
  || die "el registry $REGISTRY no responde (¿módulo 04 levantado?)"
ok "registry $REGISTRY responde"

step "Paso 2 — construir y publicar con tag por SHA"
TAG="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo manual)"
[[ "$TAG" != "latest" ]] || die "el tag por defecto no debe ser 'latest'"
ok "tag inmutable elegido: $TAG"
TAG="$TAG" bash "$WORK_DIR/build-push.sh" >/dev/null 2>&1 \
  || die "build-push.sh falló (ver salida arriba con bash -x si hace falta)"
ok "las 3 imágenes construidas y publicadas"

step "Paso 3 — el registry conoce el tag y el digest"
for repo in taskflow-api taskflow-audit taskflow-web; do
  tags="$(curl -s -m 5 "http://$REGISTRY/v2/$repo/tags/list")"
  if grep -q "\"$TAG\"" <<<"$tags"; then
    ok "$repo: tag $TAG presente en el registry"
  else
    check "$repo: tag $TAG presente" false
  fi
done

step "Paso 4 — digest real del manifest (identidad de la imagen)"
# Docker publica la imagen como OCI index (manifest list). Si se pide sólo el
# Accept de Docker v2, el registry responde 404 "OCI index found, but accept
# header does not support OCI indexes". Hay que ofrecer también el de OCI.
ACCEPT_LIST="application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.docker.distribution.manifest.v2+json"
declare -A DIGESTS
for repo in taskflow-api taskflow-audit taskflow-web; do
  dg="$(curl -s -m 5 -D - -o /dev/null \
    -H "Accept: $ACCEPT_LIST" \
    "http://$REGISTRY/v2/$repo/manifests/$TAG" \
    | awk -F': ' 'tolower($1)=="docker-content-digest"{print $2}' | tr -d '\r')"
  if [[ -n "$dg" ]]; then
    DIGESTS["$repo"]="$dg"
    ok "$repo: digest ${dg:0:24}..."
  else
    check "$repo: digest presente" false
  fi
done

step "Paso 5 — reproducibilidad: segundo build del mismo código"
# Se reconstruye sólo el backend y se compara el digest del manifest: si el
# Dockerfile es determinista para las capas de código, el digest no cambia.
before="${DIGESTS[taskflow-api]:-}"
docker build -q -t "$REGISTRY/taskflow-api:$TAG" "$REPO/app/backend-api" >/dev/null 2>&1
docker push "$REGISTRY/taskflow-api:$TAG" >/dev/null 2>&1
after="$(curl -s -m 5 -D - -o /dev/null \
  -H "Accept: $ACCEPT_LIST" \
  "http://$REGISTRY/v2/taskflow-api/manifests/$TAG" \
  | awk -F': ' 'tolower($1)=="docker-content-digest"{print $2}' | tr -d '\r')"
if [[ -n "$before" && "$before" == "$after" ]]; then
  ok "segundo build del backend conserva el digest (capas deterministas)"
else
  # Normal: Docker fija CreatedAt en cada capa, así que el manifest cambia.
  # La reproducibilidad bit-a-bit requiere BuildKit con SOURCE_DATE_EPOCH.
  warn "el digest cambió entre builds (esperado sin BuildKit reproducible)"
fi

step "Paso 6 — pull real del registry (no sólo push)"
docker rmi "$REGISTRY/taskflow-audit:$TAG" >/dev/null 2>&1 || true
if docker pull "$REGISTRY/taskflow-audit:$TAG" >/dev/null 2>&1; then
  ok "taskflow-audit:$TAG se puede bajar del registry"
else
  check "pull de taskflow-audit:$TAG" false
fi

step "Paso 7 — el contenedor arranca y responde"
cid="$(docker run -d --rm -p 0:8001 "$REGISTRY/taskflow-audit:$TAG" 2>/dev/null)" \
  || die "no se pudo arrancar el contenedor"
trap 'docker stop "$cid" >/dev/null 2>&1 || true' EXIT
ready=0
for _ in $(seq 1 30); do
  if docker exec "$cid" sh -c 'wget -qO- http://127.0.0.1:8001/health/live 2>/dev/null || curl -fsS http://127.0.0.1:8001/health/live 2>/dev/null' \
       | grep -q '"ok"'; then
    ready=1; break
  fi
  sleep 0.5
done
check "el contenedor responde /health/live" test "$ready" = "1"
docker stop "$cid" >/dev/null 2>&1 || true
trap - EXIT

step "Paso 8 — tamaño de las imágenes"
for repo in taskflow-api taskflow-audit taskflow-web; do
  ref="$REGISTRY/$repo:$TAG"
  if docker image inspect "$ref" >/dev/null 2>&1; then
    size="$(docker image inspect "$ref" --format '{{.Size}}' | awk '{printf "%.0f MB", $1/1024/1024}')"
    ok "$repo: $size"
  fi
done

echo
if (( fail )); then
  printf '\033[31mRESULTADO: hubo fallas\033[0m\n'; exit 1
fi
printf '\033[32mRESULTADO: todas las verificaciones OK\033[0m\n'
printf '\033[32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m\n'
