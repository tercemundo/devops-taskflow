#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 04: docker commit simple
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/04_docker_commit_simple.sh"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mFALLA:\033[0m %s\n' "$*" >&2; exit 1; }

if ! docker images alpine:latest -q | grep -q .; then
  step "Escenario no encontrado: ejecutando setup"
  bash "$SETUP" >/dev/null
fi

step "Paso 1 — Crear contenedor con archivo"
docker run --name mi-alpine alpine:latest sh -c 'echo "hola desde commit" > /mensaje.txt' >/dev/null
docker ps -a --filter name=mi-alpine -q | grep -q . || die "Contenedor no creado"
ok "Contenedor mi-alpine creado con archivo"

step "Paso 2 — Hacer commit a imagen nueva"
docker commit mi-alpine mi-usuario/mi-alpine:v1 >/dev/null
docker images mi-usuario/mi-alpine:v1 -q | grep -q . || die "Imagen no creada"
ok "docker commit crea imagen mi-usuario/mi-alpine:v1"

step "Paso 3 — Verificar archivo en imagen nueva"
OUT=$(docker run --rm mi-usuario/mi-alpine:v1 cat /mensaje.txt)
[[ "$OUT" == "hola desde commit" ]] || die "Archivo no persiste: $OUT"
echo "  Contenido: $OUT"
ok "Imagen nueva contiene /mensaje.txt"

step "Paso 4 — Commit con metadata y CMD"
docker commit \
  --author "Test <test@test.com>" \
  --message "Test commit" \
  --change 'CMD ["cat", "/mensaje.txt"]' \
  mi-alpine mi-usuario/mi-alpine:v2 >/dev/null

OUT2=$(docker run --rm mi-usuario/mi-alpine:v2)
[[ "$OUT2" == "hola desde commit" ]] || die "CMD no ejecuta: $OUT2"
echo "  CMD output: $OUT2"
ok "Commit con --change CMD ejecuta al arrancar"

step "Paso 5 — Verificar capas (history)"
LAYERS_V1=$(docker history mi-usuario/mi-alpine:v1 --format "{{.CreatedBy}}" | wc -l)
LAYERS_ALPINE=$(docker history alpine:latest --format "{{.CreatedBy}}" | wc -l)
echo "  Capas alpine:latest: $LAYERS_ALPINE"
echo "  Capas mi-alpine:v1:  $LAYERS_V1"
[[ "$LAYERS_V1" -ge "$LAYERS_ALPINE" ]] || die "Imagen commit debería tener más capas"
ok "Imagen commit tiene capa extra sobre alpine"

step "Paso 6 — Limpieza"
docker rm -f mi-alpine 2>/dev/null || true
docker rmi mi-usuario/mi-alpine:v1 mi-usuario/mi-alpine:v2 2>/dev/null || true
ok "Limpieza completada"

echo
echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
exit 0
