#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 04: workers con Gitea act_runner
#
# Por defecto: checks estáticos y YAML opcional, sin red ni Docker.
# RUN_GITEA_LIVE=1: GET a la API local para validar runner5-dind y sus labels.
# RUN_GITEA_DIAGNOSTIC=1 (junto con live): un workflow_dispatch no secreto.
# NUNCA descarga/registra runners, no publica código ni modifica el runner.
# Credenciales: /home/devops/devops-taskflow-tools/gitea-runtime/gitea.env.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/06_cicd/04_lab_runners_github_hosted_y_self_hosted.sh"
WORK_DIR="/tmp/lab-cicd-runners"
WORKFLOW="$WORK_DIR/.gitea/workflows/runners-comparativo.yml"
RUNNER_CONFIG="$WORK_DIR/runner-config.example.yml"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
RUN_GITEA_DIAGNOSTIC="${RUN_GITEA_DIAGNOSTIC:-0}"
EXPECTED_RUNNER="${EXPECTED_RUNNER:-${GITEA_RUNNER_NAME:-taskflow-docker-01}}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

for value in "$RUN_GITEA_LIVE" "$RUN_GITEA_DIAGNOSTIC"; do
  [[ "$value" =~ ^[01]$ ]] || die "RUN_GITEA_LIVE y RUN_GITEA_DIAGNOSTIC sólo admiten 0 o 1"
done
[[ "$RUN_GITEA_DIAGNOSTIC" == "0" || "$RUN_GITEA_LIVE" == "1" ]] \
  || die "RUN_GITEA_DIAGNOSTIC=1 requiere también RUN_GITEA_LIVE=1"

if [[ ! -f "$WORKFLOW" || ! -f "$RUNNER_CONFIG" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  [[ -f "$SETUP" ]] || die "no existe el generador: $SETUP"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"
mkdir -p state
chmod 700 state

step "Paso 1 — checks de workflows, labels, capacidad y aislamiento"
fail=0
check() {
  local description="$1"
  shift
  if "$@"; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s\n' "$description"
    fail=1
  fi
}
check "workflow en .gitea/workflows" test -f "$WORKFLOW"
check "checkout integrado" grep -Fq 'uses: builtin:checkout' "$WORKFLOW"
check "selector de contenedor ubuntu-latest" grep -Fq 'runs-on: ubuntu-latest' "$WORKFLOW"
check "selector host como array de labels" grep -Fq 'runs-on: [lab-host]' "$WORKFLOW"
check "workflow manual" grep -Eq '^[[:space:]]+workflow_dispatch:' "$WORKFLOW"
check "timeout para contenedor y host" test "$(grep -c 'timeout-minutes: 5' "$WORKFLOW")" -eq 2
check "contexto runner.name" grep -Fq '${{ runner.name }}' "$WORKFLOW"
check "contexto runner.os" grep -Fq '${{ runner.os }}' "$WORKFLOW"
check "contexto runner.arch" grep -Fq '${{ runner.arch }}' "$WORKFLOW"
check "capacidad acotada" grep -Eq '^[[:space:]]+capacity:[[:space:]]+1$' "$RUNNER_CONFIG"
check "label ubuntu-latest con backend docker" \
  grep -Fq '"ubuntu-latest:docker://docker.gitea.com/runner-images:ubuntu-latest"' "$RUNNER_CONFIG"
check "label lab-host con backend host" grep -Fq '"lab-host:host"' "$RUNNER_CONFIG"
check "red de jobs en namespace runner DinD" grep -Eq '^[[:space:]]+network:[[:space:]]+host$' "$RUNNER_CONFIG"
check "jobs no privileged" grep -Eq '^[[:space:]]+privileged:[[:space:]]+false$' "$RUNNER_CONFIG"
check "sin bind mounts permitidos" grep -Eq '^[[:space:]]+valid_volumes:[[:space:]]+\[\]$' "$RUNNER_CONFIG"
if grep -Eq 'uses:[[:space:]]+(actions/|docker/|https://github\.com)' "$WORKFLOW"; then
  printf '    \033[31mFALLA:\033[0m hay una acción externa\n'
  fail=1
else
  ok "sin acciones externas"
fi
if sed 's/#.*//' "$WORKFLOW" "$RUNNER_CONFIG" \
  | grep -Eq '(/var/run/docker\.sock|privileged:[[:space:]]*true)'; then
  printf '    \033[31mFALLA:\033[0m socket del host o privileged inseguro\n'
  fail=1
else
  ok "sin docker.sock del host ni privileged: true"
fi
if grep -Eq 'toJSON[[:space:]]*\([[:space:]]*secrets|printenv|set[[:space:]]+-x|GITHUB_TOKEN|GITEA_TOKEN' "$WORKFLOW"; then
  printf '    \033[31mFALLA:\033[0m diagnóstico potencialmente sensible\n'
  fail=1
else
  ok "diagnóstico sin secretos ni volcado del entorno"
fi
[[ "$fail" -eq 0 ]] || die "fallaron los checks estructurales o de seguridad"

step "Paso 2 — validación YAML si PyYAML ya está disponible"
if command -v python3 >/dev/null 2>&1 \
  && python3 -c 'import yaml' >/dev/null 2>&1; then
  python3 - "$WORKFLOW" "$RUNNER_CONFIG" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    workflow = yaml.safe_load(stream)
with open(sys.argv[2], encoding="utf-8") as stream:
    config = yaml.safe_load(stream)
assert isinstance(workflow, dict) and isinstance(workflow.get("jobs"), dict)
assert set(workflow["jobs"]) == {"contenedor", "host"}
assert workflow["jobs"]["contenedor"]["runs-on"] == "ubuntu-latest"
assert workflow["jobs"]["host"]["runs-on"] == ["lab-host"]
assert config["runner"]["capacity"] == 1
assert len(config["runner"]["labels"]) == 2
print("    OK: YAML parseado; jobs, selectores, capacity y labels válidos")
PY
else
  warn "PyYAML no está disponible; se omite sin instalarlo (los checks estáticos ya pasaron)"
fi

if [[ "$RUN_GITEA_LIVE" == "0" ]]; then
  step "Resultado local (modo seguro por defecto)"
  ok "validación completada; NO hubo API, dispatch, descarga, registro ni cambios remotos"
  exit 0
fi

# ---------------------------------------------------------------------------
# Live: credenciales leídas sin xtrace y nunca incluidas en argv, logs o salidas.
# La API se limita a http://localhost:3000; gitea:3000 es la URL para los jobs.
# ---------------------------------------------------------------------------
step "Paso 3 — carga oculta de credenciales y alcance local"
command -v python3 >/dev/null 2>&1 || die "el modo live requiere python3"
[[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] \
  || die "no se puede leer de forma segura $RUNTIME_ENV"
set -a
# shellcheck disable=SC1090
source "$RUNTIME_ENV"
set +a

GITEA_URL="${GITEA_URL:-${GITEA_LOCAL_URL:-${GITEA_BASE_URL:-}}}"
GITEA_URL="${GITEA_URL%/}"
[[ "$GITEA_URL" == "http://localhost:3000" ]] \
  || die "GITEA_URL debe ser exactamente http://localhost:3000 para este lab"
GITEA_REPOSITORY="${GITEA_REPOSITORY:-${GITEA_REPO_FULL_NAME:-}}"
if [[ -z "$GITEA_REPOSITORY" && -n "${GITEA_REPO_OWNER:-}" && -n "${GITEA_REPO:-}" ]]; then
  GITEA_REPOSITORY="$GITEA_REPO_OWNER/$GITEA_REPO"
fi
[[ "$GITEA_REPOSITORY" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] \
  || die "definí GITEA_REPOSITORY=OWNER/REPO (también se admite GITEA_REPO)"
if [[ -n "${GITEA_RUNNER_NAME:-}" && "$GITEA_RUNNER_NAME" != "$EXPECTED_RUNNER" ]]; then
  die "este lab sólo valida el runner existente $EXPECTED_RUNNER"
fi
AUTH_TOKEN="${GITEA_TOKEN:-${GITEA_ADMIN_TOKEN:-${GITEA_ACCESS_TOKEN:-}}}"
AUTH_USER="${GITEA_USERNAME:-${GITEA_USER:-${GITEA_ADMIN_USER:-}}}"
AUTH_PASSWORD="${GITEA_PASSWORD:-${GITEA_ADMIN_PASSWORD:-}}}"
if [[ -z "$AUTH_TOKEN" && ( -z "$AUTH_USER" || -z "$AUTH_PASSWORD" ) ]]; then
  die "faltan GITEA_TOKEN/GITEA_ADMIN_TOKEN o usuario+contraseña en gitea.env"
fi
ok "credenciales presentes (valores ocultos); destino API limitado a localhost"

# Cliente HTTP stdlib: token/basic auth viaja por ambiente, no por argumentos.
# Las respuestas se guardan con umask 077 y sólo se imprimen campos no secretos.
gitea_api() {
  local method="$1" api_path="$2" output="$3" payload="${4:-}"
  TF_API_URL="$GITEA_URL" \
  TF_API_METHOD="$method" \
  TF_API_PATH="$api_path" \
  TF_API_OUTPUT="$output" \
  TF_API_PAYLOAD="$payload" \
  TF_API_TOKEN="$AUTH_TOKEN" \
  TF_API_USER="$AUTH_USER" \
  TF_API_PASSWORD="$AUTH_PASSWORD" \
    python3 - <<'PY'
import base64
import os
from pathlib import Path
import sys
import urllib.error
import urllib.request

url = os.environ["TF_API_URL"] + os.environ["TF_API_PATH"]
payload = os.environ["TF_API_PAYLOAD"].encode("utf-8")
request = urllib.request.Request(
    url,
    data=payload if os.environ["TF_API_METHOD"] != "GET" else None,
    method=os.environ["TF_API_METHOD"],
)
token = os.environ["TF_API_TOKEN"]
if token:
    request.add_header("Authorization", "token " + token)
else:
    raw = os.environ["TF_API_USER"] + ":" + os.environ["TF_API_PASSWORD"]
    request.add_header("Authorization", "Basic " + base64.b64encode(raw.encode()).decode())
request.add_header("Accept", "application/json")
if payload:
    request.add_header("Content-Type", "application/json")
try:
    with urllib.request.urlopen(request, timeout=15) as response:
        body = response.read()
except urllib.error.HTTPError as exc:
    print(f"ERROR: Gitea respondió HTTP {exc.code} en {exc.url}", file=sys.stderr)
    raise SystemExit(1)
except (urllib.error.URLError, TimeoutError) as exc:
    print("ERROR: no se pudo consultar la API local de Gitea", file=sys.stderr)
    raise SystemExit(1)
Path(os.environ["TF_API_OUTPUT"]).write_bytes(body)
PY
}

step "Paso 4 — runner5-dind registrado/online vía API local (sólo GET)"
RUNNERS_JSON="$WORK_DIR/state/runners.json"
: > "$RUNNERS_JSON"
if ! gitea_api GET "/api/v1/admin/actions/runners" "$RUNNERS_JSON"; then
  warn "sin acceso admin; se intenta la lista de runners del repositorio, también por GET"
  : > "$RUNNERS_JSON"
  gitea_api GET "/api/v1/repos/$GITEA_REPOSITORY/actions/runners" "$RUNNERS_JSON"
fi
python3 - "$RUNNERS_JSON" "$EXPECTED_RUNNER" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    payload = json.load(stream)
runners = payload.get("runners", [])
matching = [runner for runner in runners if runner.get("name") == sys.argv[2]]
assert len(matching) == 1, f"se esperaba exactamente un runner {sys.argv[2]}"
runner = matching[0]
assert str(runner.get("status", "")).lower() == "online", \
    f"{sys.argv[2]} no está online (status={runner.get('status', 'ausente')})"
assert not runner.get("disabled", False), f"{sys.argv[2]} está deshabilitado"
labels = {label.get("name") for label in runner.get("labels", [])}
missing = {"ubuntu-latest", "lab-host"} - labels
assert not missing, "faltan labels: " + ",".join(sorted(missing))
print(f"    OK: {sys.argv[2]} registrado y online; busy={bool(runner.get('busy'))}")
print("    OK: labels ubuntu-latest y lab-host presentes; no se modificó el runner")
PY

if [[ "$RUN_GITEA_DIAGNOSTIC" == "0" ]]; then
  ok "modo live terminado: únicamente GET; no hubo dispatch ni cambios"
  unset AUTH_TOKEN AUTH_USER AUTH_PASSWORD TF_API_TOKEN TF_API_USER TF_API_PASSWORD
  exit 0
fi

step "Paso 5 — un dispatch de diagnóstico no secreto (opt-in adicional)"
warn "se ejecutarán los jobs contenedor y host en runners existentes; código no confiable prohibido"
GITEA_REF="${GITEA_REF:-${GITEA_BRANCH:-refs/heads/main}}"
[[ "$GITEA_REF" == refs/heads/* ]] || GITEA_REF="refs/heads/$GITEA_REF"
[[ "$GITEA_REF" =~ ^refs/heads/[A-Za-z0-9._/-]+$ && "$GITEA_REF" != *..* ]] \
  || die "GITEA_REF/GITEA_BRANCH no es una rama válida"
WORKFLOW_ID="runners-comparativo.yml"
RUNS_BEFORE_JSON="$WORK_DIR/state/runs-before.json"
RUNS_AFTER_JSON="$WORK_DIR/state/runs-after.json"
DISPATCH_JSON="$WORK_DIR/state/dispatch-response.json"
RUNS_PATH="/api/v1/repos/$GITEA_REPOSITORY/actions/workflows/$WORKFLOW_ID/runs?event=workflow_dispatch&per_page=50"
gitea_api GET "$RUNS_PATH" "$RUNS_BEFORE_JSON"
BEFORE_ID="$(python3 - "$RUNS_BEFORE_JSON" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    runs = json.load(stream).get("workflow_runs", [])
print(max((int(run.get("id", 0)) for run in runs), default=0))
PY
)"
DISPATCH_PAYLOAD="$(python3 -c \
  'import json,sys; print(json.dumps({"ref":sys.argv[1],"inputs":{}}))' "$GITEA_REF")"
: > "$DISPATCH_JSON"
gitea_api POST \
  "/api/v1/repos/$GITEA_REPOSITORY/actions/workflows/$WORKFLOW_ID/dispatches" \
  "$DISPATCH_JSON" "$DISPATCH_PAYLOAD"
printf '%s\n' "$GITEA_REF" > "$WORK_DIR/state/diagnostic-ref"
ok "dispatch aceptado; no se publicó código ni se consultaron logs"

RUN_SUMMARY=""
for (( attempt = 1; attempt <= 12; attempt++ )); do
  : > "$RUNS_AFTER_JSON"
  gitea_api GET "$RUNS_PATH" "$RUNS_AFTER_JSON"
  if RUN_SUMMARY="$(python3 - "$RUNS_AFTER_JSON" "$BEFORE_ID" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    runs = json.load(stream).get("workflow_runs", [])
new_runs = [run for run in runs if int(run.get("id", 0)) > int(sys.argv[2])]
if not new_runs:
    raise SystemExit(1)
run = max(new_runs, key=lambda item: int(item.get("id", 0)))
print(f"{run.get('id')}\t{run.get('status', 'desconocido')}\t{run.get('conclusion') or '-'}")
PY
  )"; then
    break
  fi
  sleep 5
done
[[ -n "$RUN_SUMMARY" ]] || die "el dispatch fue aceptado pero el run aún no aparece en la API"
IFS=$'\t' read -r RUN_ID RUN_STATUS RUN_CONCLUSION <<< "$RUN_SUMMARY"
ok "run diagnóstico visible: id=$RUN_ID status=$RUN_STATUS conclusion=$RUN_CONCLUSION"
echo "  No se imprimen logs, variables, secretos ni datos de otros runners."
echo "  El cleanup local no cancela ni borra runs y nunca desregistra runners."
unset AUTH_TOKEN AUTH_USER AUTH_PASSWORD TF_API_TOKEN TF_API_USER TF_API_PASSWORD
