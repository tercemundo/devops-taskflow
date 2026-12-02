#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02: Docker y Gitea Container Registry
# Local por defecto: contenedor e imágenes propias + /tmp/lab-cicd-dockerhub.
# Los artefactos del registry se conservan salvo CLEANUP_GITEA_LIVE=1, que
# borra únicamente los tags exactos registrados en .live-images mediante API.
# No ejecuta prune ni toca recursos sin guarda de propiedad.
# ============================================================================
set -euo pipefail
set +x

LAB="/tmp/lab-cicd-dockerhub"
EXPECTED_LAB="/tmp/lab-cicd-dockerhub"
OWNER="02_lab_docker_build_y_push_dockerhub"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
LOCAL_IMAGE="taskflow-cicd-dockerhub:local"
CONTAINER="tf-cicd-dockerhub-smoke"
CLEANUP_GITEA_LIVE="${CLEANUP_GITEA_LIVE:-0}"
FAILED=0
PRESERVE_LAB=0
LIVE_REFS=()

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

valid_live_ref() {
  [[ "$1" =~ ^localhost:3000/taskflow/taskflow-cicd-lab:lab-[0-9]{8}T[0-9]{6}Z-[0-9]+$ ]]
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

delete_registry_tag() {
  GITEA_API_PACKAGE_TAG="$1" python3 <<'PY'
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

owner = os.environ["GITEA_REPO_OWNER"]
tag = os.environ["GITEA_API_PACKAGE_TAG"]
path = "/packages/{}/container/taskflow-cicd-lab/{}".format(
    urllib.parse.quote(owner, safe=""), urllib.parse.quote(tag, safe="")
)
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
        print(f"ERROR: Gitea devolvió HTTP {exc.code} al borrar el tag {tag}", file=sys.stderr)
        raise SystemExit(1)
except (urllib.error.URLError, TimeoutError, OSError):
    print(f"ERROR: no se pudo contactar Gitea para borrar el tag {tag}", file=sys.stderr)
    raise SystemExit(1)
PY
}

remove_local_image() { # docker rmi quita el tag LOCAL; no borra el registry
  local image="$1" actual_owner=""
  if ! docker image inspect "$image" >/dev/null 2>&1; then
    echo "  imagen local $image -> no existe (ya limpio)"
    return 0
  fi
  actual_owner="$(docker image inspect "$image" \
    --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)"
  if [[ "$actual_owner" != "$OWNER" ]]; then
    echo "ERROR: $image no tiene la guarda $OWNER; se conserva." >&2
    FAILED=1
    return 0
  fi
  echo "Eliminando tag local $image ..."
  docker rmi "$image" >/dev/null || FAILED=1
}

if [[ -s "$LAB/.live-images" ]]; then
  while IFS= read -r live_ref; do
    [[ -n "$live_ref" ]] || continue
    LIVE_REFS+=("$live_ref")
  done < "$LAB/.live-images"
fi

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  DOCKER_OK=1
else
  DOCKER_OK=0
fi

echo "OBJETOS LOCALES A ELIMINAR (exclusivos de este ejercicio)"
if (( DOCKER_OK )); then
  if docker container inspect "$CONTAINER" >/dev/null 2>&1; then
    echo "  contenedor: $CONTAINER"
  else
    echo "  contenedor: $CONTAINER -> no existe (ya limpio)"
  fi
  docker image inspect "$LOCAL_IMAGE" >/dev/null 2>&1 \
    && echo "  imagen local: $LOCAL_IMAGE" \
    || echo "  imagen local: $LOCAL_IMAGE -> no existe (ya limpio)"
else
  echo "  recursos Docker -> no verificables (Docker no disponible)"
fi
if (( ${#LIVE_REFS[@]} )); then
  printf '  tag local adicional: %s\n' "${LIVE_REFS[@]}"
fi
if [[ -e "$LAB" ]]; then
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
else
  echo "  directorio: $LAB -> no existe (ya limpio)"
fi
if [[ "$CLEANUP_GITEA_LIVE" == "1" ]]; then
  echo "  artefactos registry registrados: se eliminarán por tag exacto (opt-in)"
else
  echo "  artefactos registry: se conservan"
fi
echo

# Primero se validan TODAS las referencias: nunca se interpreta una línea
# arbitraria del archivo como una orden de borrado remoto.
if [[ "$CLEANUP_GITEA_LIVE" == "1" ]]; then
  command -v python3 >/dev/null 2>&1 || {
    echo "ERROR: el borrado live requiere python3 en PATH" >&2
    exit 1
  }
  load_gitea_runtime
  for live_ref in "${LIVE_REFS[@]}"; do
    valid_live_ref "$live_ref" || {
      echo "ERROR: referencia fuera del formato del lab; no se borra nada: $live_ref" >&2
      exit 1
    }
  done
  if (( ! ${#LIVE_REFS[@]} )); then
    echo "No hay tags registry registrados; no se borra ningún paquete completo."
  fi
  for live_ref in "${LIVE_REFS[@]}"; do
    live_tag="${live_ref##*:}"
    echo "Eliminando artefacto registry taskflow/taskflow-cicd-lab:$live_tag ..."
    if ! delete_registry_tag "$live_tag"; then
      echo "ERROR: falló el borrado remoto; se conserva $LAB para reintentar." >&2
      exit 1
    fi
  done
fi

if (( DOCKER_OK )); then
  if docker container inspect "$CONTAINER" >/dev/null 2>&1; then
    CONTAINER_OWNER="$(docker container inspect "$CONTAINER" \
      --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)"
    if [[ "$CONTAINER_OWNER" == "$OWNER" ]]; then
      echo "Eliminando contenedor propio $CONTAINER ..."
      docker rm -f "$CONTAINER" >/dev/null || FAILED=1
    else
      echo "ERROR: $CONTAINER no tiene la guarda $OWNER; se conserva." >&2
      FAILED=1
    fi
  fi

  for live_ref in "${LIVE_REFS[@]}"; do
    if valid_live_ref "$live_ref"; then
      remove_local_image "$live_ref"
    else
      echo "ERROR: referencia local fuera del formato del lab; se conserva: $live_ref" >&2
      FAILED=1
    fi
  done
  remove_local_image "$LOCAL_IMAGE"
elif (( ${#LIVE_REFS[@]} )); then
  # Conserva la lista para que una segunda corrida pueda quitar los tags locales.
  PRESERVE_LAB=1
  FAILED=1
  echo "ERROR: faltan tags locales por limpiar y Docker no está disponible; se conserva $LAB como registro." >&2
fi

if [[ -e "$LAB" && "$PRESERVE_LAB" == "0" ]]; then
  actual_owner="$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)"
  if [[ "$actual_owner" == "$OWNER" ]]; then
    echo "Eliminando $LAB, incluida su Docker config aislada ..."
    rm -rf -- "$LAB"
  else
    echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se conserva." >&2
    FAILED=1
  fi
fi

if (( FAILED )); then
  echo "Limpieza incompleta: se preservaron objetos sin guarda o hubo un error." >&2
  exit 1
fi
echo "OK: limpieza completada."
if [[ "$CLEANUP_GITEA_LIVE" == "0" ]]; then
  echo "Los artefactos de Gitea Container Registry se conservaron."
else
  echo "Sólo se eliminaron los tags registry registrados; el paquete completo no se borró."
fi
