#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02 (10_app_integrador): build y push al registry
# Módulo: 10_app_integrador
#
# Borra:
#   . el escenario local /tmp/lab-app-build
#   . (opcional) las imágenes del lab en el registry local y del daemon, si se
#     pasó APP_CLEANUP_IMAGES=1. Sólo toca taskflow-api|audit|web con el tag
#     del SHA actual (o el indicado con TAG=).
#
# Requiere APP_CLEANUP_CONFIRM=/tmp/lab-app-build para borrar el directorio.
# NO toca otras imágenes ni el registry de otros labs.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-app-build"
EXPECTED_LAB="/tmp/lab-app-build"
OWNER="02_lab_build_push_registry"
REPO="/home/devops/devops-taskflow"
REGISTRY="${REGISTRY:-127.0.0.1:5000}"
DELETE_IMAGES="${APP_CLEANUP_IMAGES:-0}"
CONFIRM_TOKEN="$EXPECTED_LAB"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpia un enlace simbólico: $LAB"

TAG="${TAG:-$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo manual)}"

echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
echo "  - directorio $LAB"
if [[ "$DELETE_IMAGES" == "1" ]]; then
  echo "  - imágenes locales con tag $TAG:"
  for repo in taskflow-api taskflow-audit taskflow-web; do
    echo "      $REGISTRY/$repo:$TAG"
  done
fi

if [[ "${APP_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo
  echo "AVISO: sin el token no se borra nada. Volvé a correr con:"
  echo "       APP_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "==> Limpieza confirmada ($CONFIRM_TOKEN)"

if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  rm -rf -- "$LAB"
  echo "  $LAB eliminado"
else
  echo "  $LAB no existía"
fi

if [[ "$DELETE_IMAGES" == "1" ]]; then
  for repo in taskflow-api taskflow-audit taskflow-web; do
    ref="$REGISTRY/$repo:$TAG"
    if ! docker image inspect "$ref" >/dev/null 2>&1; then
      echo "  $ref no existe"
      continue
    fi
    # No se borra si algún contenedor (aun detenido) la usa.
    users="$(docker ps -a --filter "ancestor=$ref" --format '{{.Names}}' 2>/dev/null)"
    if [[ -n "$users" ]]; then
      echo "  AVISO: $ref en uso por: $users — no se borra"
      continue
    fi
    docker rmi "$ref" >/dev/null 2>&1 && echo "  $ref borrada" || echo "  ERROR: no se pudo borrar $ref"
  done
  echo "  NOTA: la capa del registry conserva el tag; el GC del registry lo"
  echo "        recolecta aparte (no se corre un GC automático para no tocar otros labs)."
fi

echo
echo "OK: limpieza del lab 02 completada."
