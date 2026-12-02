#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — CI/CD 05: Gitea API + gt, variables y secretos
# Por defecto: validación local, sin autenticación, red ni mutaciones.
# Live: RUN_GITEA_LIVE=1 + ALLOW_GITEA_MUTATIONS=1 + repo confirmado.
# Nunca muestra tokens, el valor del secreto ni logs de Actions.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.sh"
WORK_DIR="/tmp/lab-cicd-ghcli"
EXPECTED_WORK_DIR="/tmp/lab-cicd-ghcli"
WORKFLOW_PATH=".gitea/workflows/taskflow-gitea-api.yml"
WORKFLOW_FILE="taskflow-gitea-api.yml"
WORKFLOW_NAME="TaskFlow Lab 05 - Gitea API y gt"
STATE_DIR="$WORK_DIR/state"
MANIFEST="$STATE_DIR/live-manifest.tsv"
GUIDE="$WORK_DIR/comandos-gitea-gt-ejemplo.sh"
ENV_FILE="${GITEA_ENV_FILE:-/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env}"
REPO_NAME="taskflow-cicd-05"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
ALLOW_GITEA_MUTATIONS="${ALLOW_GITEA_MUTATIONS:-0}"
GITEA_LOCAL_URL="http://localhost:3000"
DUMMY_SECRET_VALUE=""
SECRET_PAYLOAD=""

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada: $WORK_DIR" >&2
  exit 1
}
[[ "$RUN_GITEA_LIVE" =~ ^[01]$ && "$ALLOW_GITEA_MUTATIONS" =~ ^[01]$ ]] || {
  echo "ERROR: RUN_GITEA_LIVE y ALLOW_GITEA_MUTATIONS sólo admiten 0 o 1" >&2
  exit 1
}
if [[ "$RUN_GITEA_LIVE" == "1" || "$ALLOW_GITEA_MUTATIONS" == "1" ]]; then
  [[ "$RUN_GITEA_LIVE" == "1" && "$ALLOW_GITEA_MUTATIONS" == "1" ]] || {
    echo "ERROR: el modo live exige ambas guardas en 1; no se ejecutó nada remoto" >&2
    exit 1
  }
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
scrub_secrets() {
  DUMMY_SECRET_VALUE=""
  GITEA_TOKEN=""
  unset LAB_DUMMY 2>/dev/null || true
  if [[ -n "${SECRET_PAYLOAD:-}" && -f "$SECRET_PAYLOAD" ]]; then
    rm -f -- "$SECRET_PAYLOAD"
  fi
}
trap scrub_secrets EXIT
umask 077

command -v python3 >/dev/null 2>&1 || die "python3 es requerido; no se instala automáticamente"
if [[ ! -f "$WORK_DIR/$WORKFLOW_PATH" || ! -f "$WORK_DIR/tests/test_workflow.sh" || ! -f "$GUIDE" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  [[ -f "$SETUP" ]] || die "no existe el generador: $SETUP"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"
mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR"

step "Paso 0 — validar workflow y guía sin autenticación"
bash -n tests/test_workflow.sh
bash tests/test_workflow.sh
bash -n "$GUIDE"
bash -n "$SETUP"
for required in \
  'export GITEA_CLI_HOST="$GITEA_LOCAL_URL"' \
  'gt --host "$GITEA_LOCAL_URL" auth status' \
  'gt --host "$GITEA_LOCAL_URL" repo list' \
  '/actions/workflows' \
  '/actions/runs' \
  '/actions/variables' \
  '/actions/secrets' \
  'return_run_details=true'; do
  grep -Fq -- "$required" "$GUIDE" || die "la guía no contiene: $required"
done
if grep -En '^[[:space:]]*gt[[:space:]]' "$GUIDE" \
  | grep -Fvq 'gt --host "$GITEA_LOCAL_URL"'; then
  die "hay un comando gt sin --host explícito"
fi
if grep -En '^[[:space:]]*tea[[:space:]]' "$GUIDE"; then
  die "tea es histórica y no debe ejecutarse en esta respuesta"
fi
ok "workflow, comandos curl y gt validados; ningún comando remoto fue ejecutado"

step "Paso 1 — gt disponible, sin consultar autenticación ni DNS"
GITEA_CLI_HOST="$GITEA_LOCAL_URL"
export GITEA_CLI_HOST
if command -v gt >/dev/null 2>&1; then
  gt --host "$GITEA_LOCAL_URL" --help >/dev/null
  gt --host "$GITEA_LOCAL_URL" repo list --help >/dev/null
  ok "gt está disponible y expone repo list; auth/repos live siguen siendo opt-in"
else
  warn "gt no está en PATH; se omite, no se instala y curl/API sigue siendo suficiente"
fi
warn "tea es la CLI histórica; no se detecta, instala ni utiliza"

step "Paso 2 — actionlint compatible con la extensión builtin de runner 5"
if command -v actionlint >/dev/null 2>&1; then
  # actionlint no conoce builtin:checkout. Se ignora únicamente ese error de
  # formato; el resto del YAML, expresiones y acción local sigue validándose.
  actionlint -color=false \
    -ignore 'specifying action "builtin:checkout" in invalid format.*' \
    "$WORKFLOW_PATH"
  ok "actionlint validó el workflow con una excepción acotada a builtin:checkout"
else
  warn "actionlint no está instalado; los checks estáticos ya pasaron y no se instala"
fi

if [[ "$RUN_GITEA_LIVE" == "0" ]]; then
  step "Resultado local (modo seguro por defecto)"
  echo "No se ejecutó auth status, repo list, runner list ni curl contra Gitea."
  echo "No se crearon repos, variables, secretos, commits ni runs."
  echo "Live: RUN_GITEA_LIVE=1 ALLOW_GITEA_MUTATIONS=1 CONFIRM_GITEA_REPOSITORY=taskflow-cicd-05 ..."
  ok "TODAS LAS VERIFICACIONES OFFLINE PASARON"
  exit 0
fi

# ---------------------------------------------------------------------------
# MODO LIVE: toda operación contra Gitea queda debajo de esta línea.
# ---------------------------------------------------------------------------
step "Paso 3 — autorización live, credenciales ocultas y objeto exacto"
[[ "${CONFIRM_GITEA_REPOSITORY:-}" == "$REPO_NAME" ]] \
  || die "definí CONFIRM_GITEA_REPOSITORY=taskflow-cicd-05; no se ejecutó ninguna mutación"
[[ -f "$ENV_FILE" && ! -L "$ENV_FILE" && -O "$ENV_FILE" ]] \
  || die "el archivo runtime debe existir, ser regular, no symlink y pertenecer al usuario: $ENV_FILE"
# shellcheck source=/dev/null
set -a
source "$ENV_FILE"
set +a
GITEA_LOCAL_URL="${GITEA_LOCAL_URL:-http://localhost:3000}"
GITEA_LOCAL_URL="${GITEA_LOCAL_URL%/}"
[[ "$GITEA_LOCAL_URL" == "http://localhost:3000" ]] \
  || die "GITEA_LOCAL_URL debe ser exactamente http://localhost:3000 en este lab"
[[ -n "${GITEA_TOKEN:-}" ]] || die "falta GITEA_TOKEN en $ENV_FILE; no se mostró su contenido"
GITEA_CLI_HOST="$GITEA_LOCAL_URL"
export GITEA_CLI_HOST
API="$GITEA_LOCAL_URL/api/v1"
AUTH="Authorization: token ${GITEA_TOKEN}"
command -v curl >/dev/null 2>&1 || die "el modo live requiere curl"
[[ ! -e "$MANIFEST" ]] \
  || die "ya existe $MANIFEST; revisá/cleanupeá la ejecución live anterior"

if command -v gt >/dev/null 2>&1; then
  gt --host "$GITEA_LOCAL_URL" auth status >/dev/null 2>&1 \
    || die "gt no pudo validar la autenticación local; revisá GITEA_CLI_HOST y el PAT"
  gt --host "$GITEA_LOCAL_URL" repo list >/dev/null \
    || die "gt repo list falló con --host explícito"
  RUNNERS_FILE="$STATE_DIR/gt-runners.txt"
  gt --host "$GITEA_LOCAL_URL" runner list --global > "$RUNNERS_FILE" \
    || die "no se pudo listar runners; el PAT necesita read:admin para este preflight"
  chmod 600 "$RUNNERS_FILE"
  grep -Eiq 'taskflow-docker-01.*online|online.*taskflow-docker-01' "$RUNNERS_FILE" \
    || die "runner5-dind no figura online; no se creó el repo ni se despachó nada"
  ok "gt auth status, repo list y runner list --global verificados con host local"
else
  warn "gt no está disponible: se omite el preflight de runner; curl verificará la API"
fi

HTTP_CODE=""
api_call() { # método ruta salida [payload-json]
  local method="$1" route="$2" output="$3" payload="${4:-}"
  local args=(
    --silent --show-error --connect-timeout 5 --max-time 60
    --request "$method" --output "$output" --write-out '%{http_code}'
    --header "$AUTH" --header 'Accept: application/json'
  )
  if [[ -n "$payload" ]]; then
    args+=(--header 'Content-Type: application/json' --data-binary "@$payload")
  fi
  HTTP_CODE="$(curl "${args[@]}" "$API$route")" \
    || die "curl no pudo completar $method $route; cuerpo/token no mostrados"
  chmod 600 "$output" 2>/dev/null || true
}
api_expect() { # descripción códigos-esperados...
  local description="$1" expected
  shift
  for expected in "$@"; do
    [[ "$HTTP_CODE" == "$expected" ]] && return 0
  done
  die "$description devolvió HTTP $HTTP_CODE; respuesta no volcada para proteger datos"
}

step "Paso 4 — identidad API y repo taskflow-cicd-05 ausente"
api_call GET /user "$STATE_DIR/user.json"
api_expect "GET /user" 200
OWNER="$(python3 - "$STATE_DIR/user.json" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    login = json.load(stream).get("login", "")
if not re.fullmatch(r"[A-Za-z0-9_.-]+", login):
    raise SystemExit("login inválido")
print(login)
PY
)" || die "no se pudo obtener el usuario autenticado"
REPO="$OWNER/$REPO_NAME"
api_call GET "/repos/$REPO" "$STATE_DIR/repo-preexistente.json"
case "$HTTP_CODE" in
  404) ;;
  200) die "$REPO ya existe; no se adopta ni se sobrescribe un objeto potencialmente ajeno" ;;
  *) die "la comprobación de $REPO devolvió HTTP $HTTP_CODE" ;;
esac

RUN_VERSION="1.0.0-lab.$(date +%s).$$"
RUN_TITLE="lab05-lab-${RUN_VERSION}"
OWNERSHIP="taskflow-lab05-$(date +%s)-$$-${RANDOM}"
printf 'repo\t%s\nrun-title\t%s\nownership\t%s\n' \
  "$REPO" "$RUN_TITLE" "$OWNERSHIP" > "$MANIFEST"
chmod 600 "$MANIFEST"

step "Paso 5 — crear el repo privado nombrado y habilitar Actions"
python3 - "$STATE_DIR/create-repo.json" "$REPO_NAME" "$OWNERSHIP" <<'PY'
import json
import sys

payload = {
    "name": sys.argv[2],
    "description": f"Lab 05 Gitea API; ownership={sys.argv[3]}",
    "private": True,
    "auto_init": True,
    "default_branch": "main",
    "readme": "Default",
}
with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump(payload, stream)
PY
api_call POST /user/repos "$STATE_DIR/repo.json" "$STATE_DIR/create-repo.json"
api_expect "crear $REPO" 201
printf 'created\t%s\n' "$REPO" >> "$MANIFEST"
printf '{"has_actions":true}\n' > "$STATE_DIR/enable-actions.json"
api_call PATCH "/repos/$REPO" "$STATE_DIR/repo-actions.json" "$STATE_DIR/enable-actions.json"
api_expect "habilitar Actions en $REPO" 200
python3 - "$STATE_DIR/repo-actions.json" "$REPO" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    repo = json.load(stream)
assert repo.get("full_name", "").casefold() == sys.argv[2].casefold()
assert repo.get("private") is True
assert repo.get("has_actions") is True
assert repo.get("default_branch") == "main"
PY
ok "repo privado $REPO creado; Actions habilitado y default_branch=main"

step "Paso 6 — publicar por Contents API únicamente el workflow validado"
python3 - "$STATE_DIR/workflow-payload.json" "$WORKFLOW_PATH" <<'PY'
import base64
import json
import sys

path = sys.argv[2]
with open(path, "rb") as stream:
    encoded = base64.b64encode(stream.read()).decode("ascii")
with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({
        "content": encoded,
        "message": "lab05: agregar workflow manual seguro",
        "branch": "main",
    }, stream)
PY
api_call PUT "/repos/$REPO/contents/$WORKFLOW_PATH" \
  "$STATE_DIR/workflow-remoto.json" "$STATE_DIR/workflow-payload.json"
api_expect "crear $WORKFLOW_PATH" 201
printf 'workflow\t%s\n' "$WORKFLOW_FILE" >> "$MANIFEST"

step "Paso 7 — crear variable no sensible y secreto ficticio sin exponerlo"
api_call GET "/repos/$REPO/actions/variables" "$STATE_DIR/variables-previas.json"
api_expect "listar variables" 200
api_call GET "/repos/$REPO/actions/secrets" "$STATE_DIR/secretos-previos.json"
api_expect "listar secretos" 200
python3 - "$STATE_DIR/variables-previas.json" "$STATE_DIR/secretos-previos.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    variables = json.load(stream)
with open(sys.argv[2], encoding="utf-8") as stream:
    secrets = json.load(stream)
assert isinstance(variables, list) and isinstance(secrets, list)
assert all(item.get("name") != "TASKFLOW_ENV" for item in variables)
assert all(item.get("name") != "TASKFLOW_DUMMY_SECRET" for item in secrets)
PY
printf '{"description":"Lab 05 ficticio","value":"lab"}\n' > "$STATE_DIR/variable.json"
api_call POST "/repos/$REPO/actions/variables/TASKFLOW_ENV" \
  "$STATE_DIR/variable-creada.json" "$STATE_DIR/variable.json"
api_expect "crear TASKFLOW_ENV" 201
printf 'variable\tTASKFLOW_ENV\n' >> "$MANIFEST"

DUMMY_SECRET_VALUE="lab05-no-es-credencial-$(date +%s)-$$-${RANDOM}-${RANDOM}"
[[ -n "$DUMMY_SECRET_VALUE" ]] || die "no se pudo generar el valor ficticio"
SECRET_PAYLOAD="$STATE_DIR/secret-payload.json"
DUMMY_FOR_JSON="$DUMMY_SECRET_VALUE" python3 - "$SECRET_PAYLOAD" <<'PY'
import json
import os
import sys

with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({"data": os.environ["DUMMY_FOR_JSON"], "description": "Lab 05 ficticio"}, stream)
PY
chmod 600 "$SECRET_PAYLOAD"
api_call PUT "/repos/$REPO/actions/secrets/TASKFLOW_DUMMY_SECRET" \
  "$STATE_DIR/secreto-creado.json" "$SECRET_PAYLOAD"
api_expect "crear TASKFLOW_DUMMY_SECRET" 201 204
rm -f -- "$SECRET_PAYLOAD"
SECRET_PAYLOAD=""
DUMMY_SECRET_VALUE=""
printf 'secret\tTASKFLOW_DUMMY_SECRET\n' >> "$MANIFEST"

api_call GET "/repos/$REPO/actions/variables/TASKFLOW_ENV" "$STATE_DIR/variable-check.json"
api_expect "verificar TASKFLOW_ENV" 200
python3 - "$STATE_DIR/variable-check.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    variable = json.load(stream)
assert variable.get("name") == "TASKFLOW_ENV"
assert variable.get("data", variable.get("value")) == "lab"
PY
api_call GET "/repos/$REPO/actions/secrets" "$STATE_DIR/secretos-check.json"
api_expect "verificar nombre del secreto" 200
python3 - "$STATE_DIR/secretos-check.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    secrets = json.load(stream)
assert sum(item.get("name") == "TASKFLOW_DUMMY_SECRET" for item in secrets) == 1
PY
ok "TASKFLOW_ENV=lab y TASKFLOW_DUMMY_SECRET creados; valor secreto nunca mostrado"

step "Paso 8 — habilitar y despachar el workflow exacto"
WORKFLOW_ID=""
deadline=$((SECONDS + 45))
while (( SECONDS < deadline )); do
  api_call GET "/repos/$REPO/actions/workflows" "$STATE_DIR/workflows.json"
  api_expect "listar workflows" 200
  WORKFLOW_ID="$(python3 - "$STATE_DIR/workflows.json" "$WORKFLOW_PATH" "$WORKFLOW_NAME" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    workflows = json.load(stream).get("workflows", [])
matches = [w for w in workflows if w.get("path") == sys.argv[2] and w.get("name") == sys.argv[3]]
if len(matches) > 1:
    raise SystemExit("hay más de un workflow con la identidad esperada")
if matches:
    print(matches[0].get("id", ""))
PY
)" || die "no se pudo identificar el workflow remoto"
  [[ -n "$WORKFLOW_ID" ]] && break
  sleep 3
done
[[ -n "$WORKFLOW_ID" && "$WORKFLOW_ID" != "None" ]] \
  || die "el workflow no apareció en Actions; no se despachó otro objeto"
api_call PUT "/repos/$REPO/actions/workflows/$WORKFLOW_ID/enable" \
  "$STATE_DIR/workflow-enable.txt"
api_expect "habilitar $WORKFLOW_FILE" 204 200
python3 - "$STATE_DIR/dispatch.json" "$RUN_VERSION" <<'PY'
import json
import sys

with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({
        "ref": "refs/heads/main",
        "inputs": {"environment": "lab", "version": sys.argv[2]},
    }, stream)
PY
api_call POST "/repos/$REPO/actions/workflows/$WORKFLOW_ID/dispatches?return_run_details=true" \
  "$STATE_DIR/dispatch-response.json" "$STATE_DIR/dispatch.json"
api_expect "dispatch de $WORKFLOW_FILE" 200
RUN_ID="$(python3 - "$STATE_DIR/dispatch-response.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    run_id = json.load(stream).get("workflow_run_id")
if not isinstance(run_id, int) or run_id <= 0:
    raise SystemExit("workflow_run_id ausente")
print(run_id)
PY
)" || die "dispatch no devolvió el ID exacto del run"
printf 'run\t%s\n' "$RUN_ID" >> "$MANIFEST"
printf '  Run propio: %s (título único %s)\n' "$RUN_ID" "$RUN_TITLE"

step "Paso 9 — observar estado y jobs por API, nunca descargar logs"
deadline=$((SECONDS + 420))
while :; do
  api_call GET "/repos/$REPO/actions/runs/$RUN_ID" "$STATE_DIR/run-$RUN_ID.json"
  api_expect "consultar run $RUN_ID" 200
  RUN_STATUS="$(python3 - "$STATE_DIR/run-$RUN_ID.json" "$RUN_TITLE" "$WORKFLOW_PATH" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    run = json.load(stream)
assert run.get("display_title") == sys.argv[2]
assert run.get("path", "").split("@", 1)[0].rsplit("/", 1)[-1] == sys.argv[3].rsplit("/", 1)[-1]
assert run.get("event") == "workflow_dispatch"
conclusion = run.get("conclusion") or ""
status = run.get("status") or ""
if conclusion and conclusion != "success":
    raise SystemExit(f"run terminó con conclusión {conclusion}")
if status in {"failure", "failed", "cancelled", "canceled", "timed_out", "skipped"}:
    raise SystemExit(f"run terminó con estado {status}")
# Gitea puede exponer status=success; la forma compatible GitHub usa
# status=completed + conclusion=success. Normalizamos ambas sin abrir logs.
if status == "success" or (status == "completed" and conclusion == "success"):
    print("completed")
else:
    print(status)
PY
)" || die "el run $RUN_ID no superó identidad/estado; ID registrado en $MANIFEST"
  [[ "$RUN_STATUS" == "completed" ]] && break
  (( SECONDS < deadline )) || die "timeout esperando el run $RUN_ID; no se descargaron logs"
  sleep 5
done
api_call GET "/repos/$REPO/actions/runs/$RUN_ID/jobs" "$STATE_DIR/jobs-$RUN_ID.json"
api_expect "consultar jobs del run $RUN_ID" 200
python3 - "$STATE_DIR/jobs-$RUN_ID.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    jobs = json.load(stream).get("jobs", [])
assert len(jobs) == 1, "se esperaba exactamente un job"
job = jobs[0]
status = job.get("status") or ""
conclusion = job.get("conclusion") or ""
assert status == "success" or (status == "completed" and conclusion == "success")
assert "ubuntu-latest" in (job.get("labels") or [])
PY
ok "run $RUN_ID y su job finalizaron success en el label ubuntu-latest"

step "Resultado live"
printf '  Repo: %s\n  Workflow: %s\n  Run ID: %s\n' "$REPO" "$WORKFLOW_ID" "$RUN_ID"
printf '  Manifiesto: %s\n' "$MANIFEST"
echo "No se descargaron ni imprimieron logs; no se mostraron tokens ni secretos."
echo "No se usó git CLI, no se publicaron paquetes y no se tocó otro repo/runner."
ok "TODAS LAS VERIFICACIONES LIVE PASARON"
