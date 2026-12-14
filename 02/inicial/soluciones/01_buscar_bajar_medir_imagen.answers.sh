#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01: Buscar, bajar y medir imagen
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/01_buscar_bajar_medir_imagen.sh"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mFALLA:\033[0m %s\n' "$*" >&2; exit 1; }

if ! docker images alpine:latest -q | grep -q .; then
  step "Escenario no encontrado: ejecutando setup"
  bash "$SETUP" >/dev/null
fi

step "Paso 1 — Buscar imagen en Docker Hub"
docker search alpine --limit 3 --format "{{.Name}} {{.IsOfficial}}" | head -3
ok "docker search devuelve resultados"

step "Paso 2 — Bajar imagen alpine:latest"
docker pull alpine:latest >/dev/null
ok "docker pull alpine:latest OK"

step "Paso 3 — Medir tamaño"
SIZE_HR=$(docker images alpine:latest --format "{{.Size}}")
SIZE_B=$(docker image inspect alpine:latest --format '{{.Size}}')
echo "  Tamaño legible: $SIZE_HR"
echo "  Tamaño bytes:   $SIZE_B"
[[ "$SIZE_B" -gt 0 ]] || die "Tamaño en bytes es 0"
ok "Imagen tiene tamaño > 0"

step "Paso 4 — Probar que funciona"
OUT=$(docker run --rm alpine:latest echo "hola desde alpine")
[[ "$OUT" == "hola desde alpine" ]] || die "Output inesperado: $OUT"
ok "docker run --rm alpine echo OK"

step "Paso 5 — Comparar con busybox (opcional)"
docker pull busybox:latest >/dev/null 2>&1 || true
BUSY_SIZE=$(docker images busybox:latest --format "{{.Size}}" 2>/dev/null || echo "N/A")
echo "  busybox:latest tamaño: $BUSY_SIZE"
ok "Comparación completada"

echo
echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
exit 0
