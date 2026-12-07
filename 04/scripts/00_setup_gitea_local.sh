#!/usr/bin/env bash
# Prepara un stack local Gitea + act_runner sin servicios ni secretos externos.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="$HERE/gitea-stack/compose.yaml"
RUNTIME_DIR="/home/devops/devops-taskflow-tools/gitea-runtime"
ENV_FILE="$RUNTIME_DIR/gitea.env"
SERVER="taskflow-gitea-server"
RUNNER="taskflow-gitea-runner"

step() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
command -v docker >/dev/null 2>&1 || die "Docker no está instalado"
command -v curl >/dev/null 2>&1 || die "curl no está instalado"
command -v python3 >/dev/null 2>&1 || die "python3 no está instalado"
docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"
[[ -f "$COMPOSE_FILE" ]] || die "falta $COMPOSE_FILE"

mkdir -p "$RUNTIME_DIR"
chmod 0700 "$RUNTIME_DIR"

set_env() {
  python3 - "$ENV_FILE" "$1" "$2" <<'PY'
from pathlib import Path
import sys
path, key, value = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
lines = path.read_text().splitlines() if path.exists() else []
prefix = key + "="
for index, line in enumerate(lines):
    if line.startswith(prefix):
        lines[index] = prefix + value
        break
else:
    lines.append(prefix + value)
path.write_text("\n".join(lines) + "\n")
path.chmod(0o600)
PY
}

if [[ ! -f "$ENV_FILE" ]]; then
  step "Generar credenciales locales (nunca se imprimen)"
  ADMIN_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_hex(24))')"
  cat > "$ENV_FILE" <<EOF
GITEA_ADMIN_USER=taskflow
GITEA_ADMIN_PASSWORD=$ADMIN_PASSWORD
GITEA_TOKEN=
GITEA_RUNNER_REGISTRATION_TOKEN=
GITEA_REPO_OWNER=taskflow
GITEA_REPO=taskflow-cicd
GITEA_LOCAL_URL=http://localhost:3000
GITEA_INSTANCE_URL=http://gitea:3000
GITEA_REGISTRY_HOST=localhost:3000
GITEA_REGISTRY_INTERNAL=gitea:3000
GITEA_RUNNER_NAME=taskflow-docker-01
EOF
  unset ADMIN_PASSWORD
fi
chmod 0600 "$ENV_FILE"
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

step "Levantar Gitea 28.4.0 en http://localhost:3000"
docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" up -d gitea

deadline=$((SECONDS + 240))
until curl -fsS http://localhost:3000/api/healthz >/dev/null 2>&1; do
  (( SECONDS < deadline )) || die "Gitea no respondió saludable dentro de 240 s"
  sleep 3
done

if ! curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
  http://localhost:3000/api/v1/users/taskflow >/dev/null 2>&1; then
  step "Crear usuario administrador ficticio taskflow"
  docker exec --user git "$SERVER" gitea admin user create \
    --username taskflow \
    --password "$GITEA_ADMIN_PASSWORD" \
    --email taskflow@example.invalid \
    --admin >/dev/null
fi

if [[ -z "${GITEA_TOKEN:-}" ]]; then
  step "Crear PAT local para API y packages (valor oculto)"
  TOKEN="$(docker exec --user git "$SERVER" gitea admin user generate-access-token \
    --username taskflow \
    --token-name taskflow-cicd \
    --scopes 'read:admin,write:package,read:package,write:repository,read:repository,write:organization,read:organization,write:user,read:user' \
    --raw | tr -d '\r\n')"
  [[ "$TOKEN" =~ ^[a-f0-9]{40}$ ]] || die "no se pudo generar el PAT local"
  set_env GITEA_TOKEN "$TOKEN"
  unset TOKEN
fi

if [[ -z "${GITEA_RUNNER_REGISTRATION_TOKEN:-}" ]]; then
  step "Generar token de registro del runner (valor oculto)"
  RUNNER_TOKEN="$(docker exec --user git "$SERVER" gitea actions generate-runner-token \
    | grep -Eo '[[:alnum:]]{40}' | tail -1)"
  [[ "$RUNNER_TOKEN" =~ ^[[:alnum:]]{40}$ ]] || die "no se pudo generar el token del runner"
  set_env GITEA_RUNNER_REGISTRATION_TOKEN "$RUNNER_TOKEN"
  unset RUNNER_TOKEN
fi

set -a
source "$ENV_FILE"
set +a

step "Registrar y levantar runner 5-dind aislado"
docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" up -d runner

runner_is_online() {
  local response
  response="$(curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
    http://localhost:3000/api/v1/admin/actions/runners 2>/dev/null || true)"
  [[ -n "$response" ]] || return 1
  python3 -c '
import json, os, sys
try:
    payload = json.load(sys.stdin)
except json.JSONDecodeError:
    raise SystemExit(1)
expected = os.environ["GITEA_RUNNER_NAME"]
runners = [r for r in payload.get("runners", []) if r.get("name") == expected]
raise SystemExit(0 if len(runners) == 1
                 and runners[0].get("status") == "online"
                 and not runners[0].get("disabled", False) else 1)
' <<<"$response"
}

deadline=$((SECONDS + 300))
until runner_is_online; do
  (( SECONDS < deadline )) || die "el runner no quedó online dentro de 300 s"
  sleep 5
done

step "Crear y habilitar repositorio base $GITEA_REPO_OWNER/$GITEA_REPO"
CODE="$(curl -sS -o "$RUNTIME_DIR/repo-create.json" -w '%{http_code}' \
  -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"$GITEA_REPO\",\"private\":true,\"auto_init\":true,\"default_branch\":\"main\"}" \
  http://localhost:3000/api/v1/user/repos)"
case "$CODE" in
  201|409|422) ;;
  *) cat "$RUNTIME_DIR/repo-create.json" >&2; die "no se pudo crear el repositorio (HTTP $CODE)" ;;
esac

curl -fsS -X PATCH \
  -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
  -H 'Content-Type: application/json' \
  -d '{"has_actions":true}' \
  "http://localhost:3000/api/v1/repos/$GITEA_REPO_OWNER/$GITEA_REPO" \
  -o "$RUNTIME_DIR/repo-config.json"

python3 - "$RUNTIME_DIR/repo-config.json" <<'PY'
import json, sys
repo = json.load(open(sys.argv[1], encoding="utf-8"))
if repo.get("has_actions") is not True:
    raise SystemExit("has_actions no quedó habilitado en el repositorio")
PY

step "Stack listo"
printf '  Gitea: http://localhost:3000\n'
printf '  Repo base: %s/%s\n' "$GITEA_REPO_OWNER" "$GITEA_REPO"
printf '  Runner: %s (Docker-in-Docker aislado)\n' "$GITEA_RUNNER_NAME"
printf '  Credenciales locales protegidas en: %s\n' "$ENV_FILE"
printf '  No se configuró ningún servicio externo ni credencial real.\n'
