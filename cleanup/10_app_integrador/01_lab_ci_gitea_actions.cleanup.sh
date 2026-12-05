#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01 (10_app_integrador): CI del monorepo en Gitea
# Módulo: 10_app_integrador
#
# Borra:
#   . el escenario local /tmp/lab-app-ci
#   . (opcional) el repo remoto taskflow/taskflow-cicd-10-ci en Gitea, si se
#     pasó APP_CLEANUP_REMOTE=1 y existe credencial en el runtime
#
# Requiere APP_CLEANUP_CONFIRM=/tmp/lab-app-ci para borrar el directorio.
# Sin el token sólo lista lo que haría. NO toca otros repos de Gitea.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-app-ci"
EXPECTED_LAB="/tmp/lab-app-ci"
OWNER="01_lab_ci_gitea_actions"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
REPO_NAME="taskflow-cicd-10-ci"
REMOTE="${APP_CLEANUP_REMOTE:-0}"
CONFIRM_TOKEN="$EXPECTED_LAB"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpia un enlace simbólico: $LAB"

echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
echo "  - directorio $LAB (copia de app/, workflow, repo git local)"
if [[ "$REMOTE" == "1" ]]; then
  echo "  - repo remoto en Gitea: $REPO_NAME (sólo este)"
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

if [[ "$REMOTE" == "1" ]]; then
  if [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$RUNTIME_ENV"
    set +a
    if [[ -n "${GITEA_TOKEN:-}" ]]; then
      code="$(curl -s -o /dev/null -w '%{http_code}' -X DELETE \
        -H "Authorization: token $GITEA_TOKEN" \
        "http://localhost:3000/api/v1/repos/${GITEA_REPO_OWNER:-taskflow}/$REPO_NAME")"
      case "$code" in
        204|200) echo "  repo remoto $REPO_NAME eliminado" ;;
        404)     echo "  repo remoto $REPO_NAME no existía" ;;
        *)       echo "  AVISO: no se pudo borrar el repo remoto (HTTP $code)" ;;
      esac
    else
      echo "  AVISO: sin GITEA_TOKEN; no se borra el repo remoto"
    fi
  else
    echo "  AVISO: sin runtime de Gitea; no se borra el repo remoto"
  fi
fi

echo
echo "OK: limpieza del lab 01 completada."
