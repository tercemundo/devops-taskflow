#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 06: PR, rama protegida y Gitea Actions
# Módulo: 01 (Git y Gitea Local desde Cero) · Integración (bloques 04 + 05)
#
# POLÍTICA DE ESTE CLEANUP
#   SIEMPRE BORRA:
#     /tmp/lab-git-06-integracion   (proyecto local y helper askpass)
#
#   SÓLO CON CLEANUP_GITEA_LIVE=1 (borrado "en vivo", aparte de lo local):
#     - el repositorio taskflow/mi-app-gitea-ci en Gitea
#
#   NUNCA TOCA:
#     - el stack de Gitea (taskflow-gitea-server / runner), ni su volumen
#     - otros repositorios de Gitea (incluido taskflow/taskflow-cicd)
#     - los .sh ni los .md del curso (scripts/, soluciones/, cleanup/)
#     - el runtime de credenciales del curso
#
# SIN EL TOKEN, ESTE CLEANUP SÓLO LISTA LO QUE BORRARÍA.
# ============================================================================
set -euo pipefail
set +x

LAB="/tmp/lab-git-06-integracion"
EXPECTED_LAB="/tmp/lab-git-06-integracion"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
GITEA_URL="http://localhost:3000"
REPO_FULL="taskflow/mi-app-gitea-ci"
CLEANUP_GITEA_LIVE="${CLEANUP_GITEA_LIVE:-0}"

case "$CLEANUP_GITEA_LIVE" in
  0|1) ;;
  *) echo "ERROR: CLEANUP_GITEA_LIVE debe valer 0 o 1" >&2; exit 1 ;;
esac
[[ "$LAB" == "$EXPECTED_LAB" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2; exit 1
}

echo "OBJETOS A ELIMINAR"
if [[ -e "$LAB" ]]; then
  echo "  1) $LAB"
  echo "       tamaño: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
  echo "       tipo  : proyecto local del ejercicio (rama feature/resta incluida)"
  find "$LAB" -maxdepth 2 | sed 's/^/         /'
else
  echo "  1) $LAB  -> no existe (ya limpio)"
fi

if [[ "$CLEANUP_GITEA_LIVE" == "1" ]]; then
  echo "  2) Gitea: $REPO_FULL            (borrado en vivo)"
else
  echo "  2) Gitea: $REPO_FULL            -> se CONSERVA"
  echo "       para borrarlo: CLEANUP_GITEA_LIVE=1 bash $0"
fi
echo

if [[ -e "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

if [[ "$CLEANUP_GITEA_LIVE" == "1" ]]; then
  [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] || {
    echo "ERROR: CLEANUP_GITEA_LIVE=1 requiere el archivo legible $RUNTIME_ENV" >&2
    exit 1
  }
  set -a
  # shellcheck source=/dev/null
  source "$RUNTIME_ENV"
  set +a

  echo "Borrando el repositorio $REPO_FULL en Gitea ..."
  code="$(curl -sS -o /tmp/.lab06-delete.json -w '%{http_code}' -X DELETE \
    -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
    "$GITEA_URL/api/v1/repos/$REPO_FULL")"
  case "$code" in
    204|404) echo "  HTTP $code (204 = borrado, 404 = ya no existía)" ;;
    *) cat /tmp/.lab06-delete.json >&2; echo "ERROR: HTTP $code" >&2; exit 1 ;;
  esac
  rm -f /tmp/.lab06-delete.json
else
  echo "No se tocó Gitea: ni el repo, ni el stack."
fi

echo "OK: limpieza completada."
echo "NO se tocaron: taskflow-gitea-server, taskflow-gitea-runner, su volumen,"
echo "otros repositorios, ni scripts/, soluciones/, cleanup/."
