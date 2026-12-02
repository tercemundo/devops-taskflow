#!/usr/bin/env bash
# Elimina el stack local completo. No toca otros proyectos Docker.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="$HERE/../../scripts/06_cicd/gitea-stack/compose.yaml"
RUNTIME_DIR="/home/devops/devops-taskflow-tools/gitea-runtime"
ENV_FILE="$RUNTIME_DIR/gitea.env"

printf 'OBJETOS A ELIMINAR:\n'
printf '  - contenedores taskflow-gitea-server y taskflow-gitea-runner\n'
printf '  - red taskflow-gitea-actions-net\n'
printf '  - volúmenes taskflow-gitea-data, taskflow-gitea-runner-data y taskflow-gitea-runner-docker\n'
printf '  - credenciales locales en %s\n' "$ENV_FILE"
printf '\nSe perderán repos, paquetes, runners y logs del stack Gitea local.\n'
printf 'Otros proyectos Docker y el registry:2 de los labs no se eliminan aquí.\n\n'

if [[ "${GITEA_CLEANUP_CONFIRM:-}" != "taskflow-gitea" ]]; then
  printf 'Para confirmar, ejecutá: GITEA_CLEANUP_CONFIRM=taskflow-gitea bash %s\n' "$0" >&2
  exit 1
fi

docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" down -v --remove-orphans
if [[ -d "$RUNTIME_DIR" ]]; then
  find "$RUNTIME_DIR" -maxdepth 1 -type f -printf '  %f\n'
  rm -rf -- "$RUNTIME_DIR"
fi

echo 'OK: stack Gitea local eliminado; otros proyectos Docker no fueron modificados.'
