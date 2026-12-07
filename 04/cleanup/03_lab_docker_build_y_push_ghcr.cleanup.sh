#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 03: registry:2 local con Gitea Actions
# Módulo: 04_cicd
#
# Quita únicamente contenedores/tags/imágenes con guarda de este lab y su
# directorio /tmp/lab-cicd-ghcr. No toca Gitea Container Registry, registry:2
# como imagen base, redes, volúmenes, runners ni recursos de otros labs.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-cicd-ghcr"
EXPECTED_LAB="/tmp/lab-cicd-ghcr"
OWNER="03_lab_docker_build_y_push_ghcr"
LOCAL_IMAGE="taskflow-cicd-registry:local"
REGISTRY_CONTAINER="taskflow-cicd-registry"
SMOKE_CONTAINER="tf-cicd-registry-smoke"
FAILED=0
PRESERVE_LAB=0

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2
  exit 1
}
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || { echo "ERROR: $LAB no es un directorio; se preserva" >&2; exit 1; }
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] || {
    echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se preserva" >&2
    exit 1
  }
fi

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  DOCKER_OK=1
else
  DOCKER_OK=0
fi

valid_live_ref() {
  [[ "$1" =~ ^127\.0\.0\.1:5000/taskflow-cicd-lab:lab-[0-9]{8}T[0-9]{6}Z-[0-9]+$ ]]
}

remove_container() {
  local container="$1" actual_owner=""
  if ! docker container inspect "$container" >/dev/null 2>&1; then
    echo "  contenedor $container -> no existe (ya limpio)"
    return 0
  fi
  actual_owner="$(docker container inspect "$container" \
    --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)"
  if [[ "$actual_owner" != "$OWNER" ]]; then
    echo "ERROR: $container no tiene la guarda $OWNER; se conserva." >&2
    FAILED=1
    PRESERVE_LAB=1
    return 0
  fi
  echo "Eliminando contenedor propio $container ..."
  docker rm -f "$container" >/dev/null || { FAILED=1; PRESERVE_LAB=1; }
}

remove_local_image() {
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
    PRESERVE_LAB=1
    return 0
  fi
  echo "Eliminando tag local $image ..."
  docker rmi "$image" >/dev/null || { FAILED=1; PRESERVE_LAB=1; }
}

echo "OBJETOS LOCALES A ELIMINAR (exclusivos de este ejercicio)"
if (( DOCKER_OK )); then
  for container in "$SMOKE_CONTAINER" "$REGISTRY_CONTAINER"; do
    if docker container inspect "$container" >/dev/null 2>&1; then
      echo "  contenedor: $container"
    else
      echo "  contenedor: $container -> no existe (ya limpio)"
    fi
  done
  docker image inspect "$LOCAL_IMAGE" >/dev/null 2>&1 \
    && echo "  imagen local: $LOCAL_IMAGE" \
    || echo "  imagen local: $LOCAL_IMAGE -> no existe (ya limpio)"
else
  echo "  recursos Docker -> no verificables (Docker no disponible)"
fi
if [[ -s "$LAB/.live-images" ]]; then
  echo "  tags locales adicionales registrados:"
  sed 's/^/    /' "$LAB/.live-images"
fi
if [[ -e "$LAB" ]]; then
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
else
  echo "  directorio: $LAB -> no existe (ya limpio)"
fi
echo

if (( DOCKER_OK )); then
  remove_container "$SMOKE_CONTAINER"
  remove_container "$REGISTRY_CONTAINER"
  if [[ -s "$LAB/.live-images" ]]; then
    while IFS= read -r live_ref; do
      [[ -n "$live_ref" ]] || continue
      if valid_live_ref "$live_ref"; then
        remove_local_image "$live_ref"
      else
        echo "ERROR: referencia fuera del formato del lab; se conserva: $live_ref" >&2
        FAILED=1
        PRESERVE_LAB=1
      fi
    done < "$LAB/.live-images"
  fi
  remove_local_image "$LOCAL_IMAGE"
elif [[ -s "$LAB/.live-images" || -e "$LAB/state/registry-container" ]]; then
  PRESERVE_LAB=1
  FAILED=1
  echo "ERROR: faltan recursos por limpiar y Docker no está disponible; se conserva $LAB como registro." >&2
fi

if [[ -e "$LAB" && "$PRESERVE_LAB" == "0" && "$FAILED" == "0" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

if (( FAILED )); then
  echo "Limpieza incompleta: se preservaron objetos sin guarda o hubo un error." >&2
  exit 1
fi
echo "OK: limpieza LOCAL completada."
echo "NO se tocó Gitea Container Registry, la red, runners, volúmenes ni otros recursos."
echo "Los tags del registry:2 del lab desaparecen con su contenedor propio, sin borrado remoto."
