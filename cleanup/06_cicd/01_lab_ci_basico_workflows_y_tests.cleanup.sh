#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01: CI básico con Gitea Actions local
# Por defecto elimina sólo /tmp/lab-cicd-basico con guarda de propiedad.
# El repo taskflow/taskflow-cicd-01 se conserva salvo CLEANUP_GITEA_LIVE=1.
# No toca Gitea, runners, red, imágenes ni otros repositorios.
# ============================================================================
set -euo pipefail
set +x

LAB="/tmp/lab-cicd-basico"
EXPECTED_LAB="/tmp/lab-cicd-basico"
OWNER="01_lab_ci_basico_workflows_y_tests"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
REPO_NAME="taskflow-cicd-01"
CLEANUP_GITEA_LIVE="${CLEANUP_GITEA_LIVE:-0}"
FAILED=0

[[ "$CLEANUP_GITEA_LIVE" == "0" || "$CLEANUP_GITEA_LIVE" == "1" ]] || {
  echo "ERROR: CLEANUP_GITEA_LIVE debe valer 0 o 1" >&2
  exit 1
}
[[ "$LAB" == "$EXPECTED_LAB" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2
  exit 1
}

load_gitea_runtime() {
  [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] || {
    echo "ERROR: CLEANUP_GITEA_LIVE=1 requiere el archivo legible $RUNTIME_ENV" >&2
    exit 1
  }
  set -a
  # shellcheck source=/dev/null
  source "$RUNTIME_ENV"
  set +a
  local name
  for name in \
    GITEA_ADMIN_USER GITEA_ADMIN_PASSWORD GITEA_TOKEN \
    GITEA_LOCAL_URL GITEA_INSTANCE_URL GITEA_REGISTRY_HOST \
    GITEA_REGISTRY_INTERNAL GITEA_REPO_OWNER; do
    [[ -n "${!name:-}" ]] || {
      echo "ERROR: falta $name en $RUNTIME_ENV" >&2
      exit 1
    }
  done
  [[ "$GITEA_LOCAL_URL" == "http://localhost:3000" && \
     "$GITEA_INSTANCE_URL" == "http://gitea:3000" && \
     "$GITEA_REGISTRY_HOST" == "localhost:3000" && \
     "$GITEA_REGISTRY_INTERNAL" == "gitea:3000" && \
     "$GITEA_REPO_OWNER" == "taskflow" ]] || {
    echo "ERROR: el runtime no coincide con las convenciones locales del lab" >&2
    exit 1
  }
}

delete_live_repo() {
  GITEA_API_PATH="/repos/$GITEA_REPO_OWNER/$REPO_NAME" python3 <<'PY'
import os
import sys
import urllib.error
import urllib.request

path = os.environ["GITEA_API_PATH"]
url = os.environ["GITEA_LOCAL_URL"].rstrip("/") + "/api/v1" + path
request = urllib.request.Request(url, method="DELETE")
request.add_header("Authorization", "token " + os.environ["GITEA_TOKEN"])
try:
    with urllib.request.urlopen(request, timeout=15):
        pass
except urllib.error.HTTPError as exc:
    exc.read()
    exc.close()
    if exc.code != 404:
        print(f"ERROR: no se pudo borrar el repo; Gitea devolvió HTTP {exc.code}", file=sys.stderr)
        raise SystemExit(1)
except (urllib.error.URLError, TimeoutError, OSError):
    print("ERROR: no se pudo contactar Gitea para borrar el repo", file=sys.stderr)
    raise SystemExit(1)
PY
}

echo "OBJETOS DE ESTE EJERCICIO"
if [[ -e "$LAB" ]]; then
  echo "  directorio local a eliminar: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
else
  echo "  directorio: $LAB -> no existe (ya limpio)"
fi
if [[ "$CLEANUP_GITEA_LIVE" == "1" ]]; then
  echo "  repositorio remoto a eliminar: taskflow/taskflow-cicd-01"
  echo "  destino: http://localhost:3000/taskflow/taskflow-cicd-01"
  echo "  motivo: opt-in explícito CLEANUP_GITEA_LIVE=1"
else
  echo "  repositorio taskflow/taskflow-cicd-01 -> se conserva"
fi
echo

if [[ "$CLEANUP_GITEA_LIVE" == "1" ]]; then
  command -v python3 >/dev/null 2>&1 || {
    echo "ERROR: el borrado live requiere python3 en PATH" >&2
    exit 1
  }
  load_gitea_runtime
  if delete_live_repo; then
    echo "OK: repo taskflow/taskflow-cicd-01 eliminado o ya inexistente."
  else
    echo "ERROR: falló el borrado del repo; se conserva también $LAB para reintentar." >&2
    exit 1
  fi
fi

if [[ -e "$LAB" ]]; then
  actual_owner="$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)"
  if [[ "$actual_owner" == "$OWNER" ]]; then
    echo "Eliminando $LAB y sus artefactos locales ..."
    rm -rf -- "$LAB"
  else
    echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se conserva." >&2
    FAILED=1
  fi
fi

if (( FAILED )); then
  echo "Limpieza incompleta: se preservaron objetos sin guarda." >&2
  exit 1
fi
echo "OK: limpieza completada."
if [[ "$CLEANUP_GITEA_LIVE" == "0" ]]; then
  echo "El repositorio local de Gitea se conservó; no se tocó el stack ni la red."
fi
