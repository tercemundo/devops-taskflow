#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02: Borrar imagen del cache
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/02_borrar_imagen_cache.sh"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mFALLA:\033[0m %s\n' "$*" >&2; exit 1; }

if ! docker images alpine:latest -q | grep -q .; then
  step "Escenario no encontrado: ejecutando setup"
  bash "$SETUP" >/dev/null
fi

step "Paso 1 — Verificar que alpine:latest existe"
docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
ok "Imagen presente en cache"

step "Paso 2 — Borrar por tag"
docker rmi alpine:latest >/dev/null
! docker images alpine:latest -q | grep -q . || die "Imagen no se borró por tag"
ok "docker rmi alpine:latest eliminó el tag"

step "Paso 3 — Volver a bajar y verificar"
docker pull alpine:latest >/dev/null
docker images alpine:latest -q | grep -q . || die "No se re-descargó"
ok "docker pull re-descarga la imagen"

step "Paso 4 — Borrar por IMAGE ID"
ID=$(docker images -q alpine:latest)
docker rmi "$ID" >/dev/null
! docker images alpine:latest -q | grep -q . || die "No se borró por ID"
ok "docker rmi <ID> elimina la imagen"

step "Paso 5 — Prune de imágenes dangling"
docker pull alpine:latest >/dev/null
docker rmi alpine:latest >/dev/null 2>&1 || true
docker image prune -f >/dev/null
ok "docker image prune -f ejecutado sin error"

echo
echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
exit 0
