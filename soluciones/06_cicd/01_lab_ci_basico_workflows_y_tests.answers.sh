#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01: CI básico con Gitea Actions local
# Local por defecto: unittest + checks + actionlint opcional, sin red Gitea.
# Live opt-in: RUN_GITEA_LIVE=1 crea/usa taskflow-cicd-01, hace push y consulta
# el run por API. Nunca muestra los valores del runtime secreto.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/06_cicd/01_lab_ci_basico_workflows_y_tests.sh"
WORK_DIR="/tmp/lab-cicd-basico"
WORKFLOW="$WORK_DIR/.gitea/workflows/ci.yml"
OWNER="01_lab_ci_basico_workflows_y_tests"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
REPO_NAME="taskflow-cicd-01"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
REQUIRE_ACTIONLINT="${REQUIRE_ACTIONLINT:-0}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$RUN_GITEA_LIVE" == "0" || "$RUN_GITEA_LIVE" == "1" ]] \
  || die "RUN_GITEA_LIVE debe valer 0 o 1"
[[ "$REQUIRE_ACTIONLINT" == "0" || "$REQUIRE_ACTIONLINT" == "1" ]] \
  || die "REQUIRE_ACTIONLINT debe valer 0 o 1"
command -v python3 >/dev/null 2>&1 \
  || die "python3 no está instalado o no está en PATH"

load_gitea_runtime() {
  [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] \
    || die "RUN_GITEA_LIVE=1 requiere el archivo legible $RUNTIME_ENV; no se contactó Gitea"
  set -a
  # shellcheck source=/dev/null
  source "$RUNTIME_ENV"
  set +a
  local name
  for name in \
    GITEA_ADMIN_USER GITEA_ADMIN_PASSWORD GITEA_TOKEN \
    GITEA_LOCAL_URL GITEA_INSTANCE_URL GITEA_REGISTRY_HOST \
    GITEA_REGISTRY_INTERNAL GITEA_REPO_OWNER; do
    [[ -n "${!name:-}" ]] || die "falta $name en $RUNTIME_ENV"
  done
  [[ "$GITEA_LOCAL_URL" == "http://localhost:3000" ]] \
    || die "GITEA_LOCAL_URL debe ser http://localhost:3000"
  [[ "$GITEA_INSTANCE_URL" == "http://gitea:3000" ]] \
    || die "GITEA_INSTANCE_URL debe ser http://gitea:3000"
  [[ "$GITEA_REGISTRY_HOST" == "localhost:3000" ]] \
    || die "GITEA_REGISTRY_HOST debe ser localhost:3000"
  [[ "$GITEA_REGISTRY_INTERNAL" == "gitea:3000" ]] \
    || die "GITEA_REGISTRY_INTERNAL debe ser gitea:3000"
  [[ "$GITEA_REPO_OWNER" == "taskflow" ]] \
    || die "GITEA_REPO_OWNER debe ser taskflow"
}

# Cliente API stdlib: el PAT viaja en un header construido en memoria, nunca en
# argv, URLs, archivos ni mensajes de error. Con allow_404=1 devuelve estado 4.
gitea_api() {
  local method="$1" api_path="$2" body="${3:-}" allow_404="${4:-0}"
  GITEA_API_METHOD="$method" \
  GITEA_API_PATH="$api_path" \
  GITEA_API_BODY="$body" \
  GITEA_API_ALLOW_404="$allow_404" \
    python3 <<'PY'
import json
import os
import sys
import urllib.error
import urllib.request

method = os.environ["GITEA_API_METHOD"]
path = os.environ["GITEA_API_PATH"]
body = os.environ["GITEA_API_BODY"]
allow_404 = os.environ["GITEA_API_ALLOW_404"] == "1"
url = os.environ["GITEA_LOCAL_URL"].rstrip("/") + "/api/v1" + path
data = body.encode("utf-8") if body else None
request = urllib.request.Request(url, data=data, method=method)
request.add_header("Accept", "application/json")
request.add_header("Authorization", "token " + os.environ["GITEA_TOKEN"])
if data is not None:
    request.add_header("Content-Type", "application/json")
try:
    with urllib.request.urlopen(request, timeout=15) as response:
        payload = response.read()
except urllib.error.HTTPError as exc:
    exc.read()
    exc.close()
    if exc.code == 404 and allow_404:
        raise SystemExit(4)
    print(f"ERROR: Gitea API {method} {path} devolvió HTTP {exc.code}", file=sys.stderr)
    raise SystemExit(1)
except (urllib.error.URLError, TimeoutError, OSError):
    print(f"ERROR: no se pudo completar Gitea API {method} {path}", file=sys.stderr)
    raise SystemExit(1)
sys.stdout.buffer.write(payload)
PY
}

if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  step "Paso 0 — cargar y validar el runtime local sin revelar secretos"
  load_gitea_runtime
  command -v git >/dev/null 2>&1 \
    || die "RUN_GITEA_LIVE=1 requiere git en PATH"
  ok "runtime completo y destinos limitados al stack Gitea local"
fi

if [[ ! -f "$WORK_DIR/taskflow.py" || ! -f "$WORKFLOW" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  bash "$SETUP" >/dev/null
fi
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] \
  || die "WORK_DIR debe ser un directorio real: $WORK_DIR"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de propiedad de este lab"
cd "$WORK_DIR"

step "Paso 1 — suite real con unittest de la biblioteca estándar"
python3 -m unittest discover -v 2>&1 | tee test-results.txt
TESTS_OK=1

step "Paso 2 — validación estructural del workflow Gitea"
python3 - "$WORKFLOW" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
lines = text.splitlines()


def block(key):
    prefix = key + ":"
    try:
        start = lines.index(prefix)
    except ValueError as exc:
        raise SystemExit(f"ERROR: falta la clave de nivel superior {key}:") from exc
    selected = []
    for line in lines[start + 1:]:
        if line and not line[0].isspace():
            break
        selected.append(line)
    return "\n".join(selected)


triggers = block("on")
for trigger in ("push", "pull_request", "workflow_dispatch"):
    if not re.search(rf"^  {re.escape(trigger)}:\s*$", triggers, re.M):
        raise SystemExit(f"ERROR: falta el trigger {trigger}")

permissions = block("permissions")
if not re.search(r"^  contents:\s*read\s*$", permissions, re.M):
    raise SystemExit("ERROR: permissions debe contener contents: read")
if re.search(r"^  [^ ]+:\s*write\s*$", permissions, re.M):
    raise SystemExit("ERROR: el workflow no necesita permisos write")

concurrency = block("concurrency")
for required in ("group:", "cancel-in-progress: true"):
    if required not in concurrency:
        raise SystemExit(f"ERROR: concurrency incompleto; falta {required}")

jobs = block("jobs")
checks = {
    "timeout-minutes": r"^    timeout-minutes:\s*10\s*$",
    "runner": r"^    runs-on:\s*ubuntu-latest\s*$",
    "checkout builtin": r"uses:\s*builtin:checkout\s*$",
    "unittest discover": r"python3 -m unittest discover -v(?:\s|$)",
    "pipefail": r"set -euo pipefail",
}
for description, pattern in checks.items():
    if not re.search(pattern, jobs, re.M):
        raise SystemExit(f"ERROR: jobs no contiene {description}")
uses = re.findall(r"^\s*uses:\s*(\S+)\s*$", jobs, re.M)
if uses != ["builtin:checkout"]:
    raise SystemExit("ERROR: el único uses permitido es builtin:checkout")
if ".github/workflows" in text or "actions/checkout" in text:
    raise SystemExit("ERROR: quedó una dependencia de acciones externas")
print("  on: push, pull_request y workflow_dispatch")
print("  permissions: contents: read; timeout y concurrency configurados")
print("  job tests: ubuntu-latest, builtin:checkout y unittest")
PY
STATIC_OK=1

step "Paso 3 — actionlint con adaptación estática para Gitea"
ACTIONLINT_OK=0
if command -v actionlint >/dev/null 2>&1; then
  python3 - "$WORKFLOW" "$(command -v actionlint)" <<'PY'
from pathlib import Path
import subprocess
import sys
import tempfile

source = Path(sys.argv[1])
actionlint = sys.argv[2]
text = source.read_text(encoding="utf-8")
if text.count("uses: builtin:checkout") != 1:
    raise SystemExit("ERROR: se esperaba exactamente un builtin:checkout")
# actionlint no conoce el esquema builtin: de Gitea. Sólo la copia temporal usa
# una referencia sintácticamente reconocible; el workflow real nunca se altera.
adapted = text.replace("uses: builtin:checkout", "uses: actions/checkout@v4")
# actionlint tampoco conoce el contexto gitea.*; sólo la copia usa su alias github.*.
adapted = adapted.replace("gitea.", "github.")
temporary = None
try:
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=source.parent,
        prefix=".actionlint-", suffix=".yml", delete=False
    ) as stream:
        stream.write(adapted)
        temporary = Path(stream.name)
    result = subprocess.run(
        [actionlint, "-color=false", str(temporary)], check=False
    )
finally:
    if temporary is not None:
        temporary.unlink(missing_ok=True)
raise SystemExit(result.returncode)
PY
  ACTIONLINT_OK=1
  ok "actionlint validó una copia temporal; el original conserva builtin:checkout"
elif [[ "$REQUIRE_ACTIONLINT" == "1" ]]; then
  die "REQUIRE_ACTIONLINT=1, pero actionlint no está en PATH; no se instaló"
else
  printf '    \033[33mAVISO:\033[0m %s\n' \
    "actionlint no está en PATH: se omitió; tests y checks estructurales sí pasaron."
fi

step "Paso 4 — run real en Gitea local estrictamente opt-in"
LIVE_RUN_OK=0
if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  version_json="$(gitea_api GET /version)" \
    || die "Gitea no respondió en el endpoint local"
  gitea_version="$(python3 -c \
    'import json,sys; print(json.load(sys.stdin).get("version", ""))' \
    <<<"$version_json")"
  [[ "$gitea_version" == 28.* ]] \
    || die "el lab requiere Gitea 28.x; la API informó otra versión"
  echo "  Gitea $gitea_version disponible; runner esperado: ubuntu-latest."

  repo_api_path="/repos/$GITEA_REPO_OWNER/$REPO_NAME"
  repo_exists=0
  repo_json=""
  if repo_json="$(gitea_api GET "$repo_api_path" "" 1)"; then
    repo_exists=1
    echo "  El repositorio local $GITEA_REPO_OWNER/$REPO_NAME ya existe; se conserva."
  else
    api_rc=$?
    [[ "$api_rc" == "4" ]] || die "no se pudo comprobar el repositorio local"
  fi

  if (( ! repo_exists )); then
    if gitea_api GET "/orgs/$GITEA_REPO_OWNER" "" 1 >/dev/null; then
      create_path="/orgs/$GITEA_REPO_OWNER/repos"
    else
      api_rc=$?
      [[ "$api_rc" == "4" ]] || die "no se pudo identificar el owner local"
      user_json="$(gitea_api GET /user)" || die "no se pudo identificar el usuario del PAT"
      python3 -c \
        'import json,sys; owner=sys.argv[1]; user=json.load(sys.stdin); sys.exit(0 if user.get("login") == owner else "ERROR: el owner no es una organización ni el usuario autenticado")' \
        "$GITEA_REPO_OWNER" <<<"$user_json"
      create_path="/user/repos"
    fi
    gitea_api POST "$create_path" \
      '{"name":"taskflow-cicd-01","description":"Lab local 01 de Gitea Actions","private":true,"auto_init":false,"default_branch":"main"}' \
      >/dev/null || die "no se pudo crear $GITEA_REPO_OWNER/$REPO_NAME"
    ok "repositorio privado $GITEA_REPO_OWNER/$REPO_NAME creado"
  fi

  gitea_api PATCH "$repo_api_path" '{"has_actions":true}' >/dev/null \
    || die "no se pudieron habilitar Actions en $REPO_NAME"

  cat <<'EOF' > .gitea-askpass.sh
#!/usr/bin/env bash
case "${1:-}" in
  Username*) printf '%s\n' "$GITEA_ADMIN_USER" ;;
  Password*) printf '%s\n' "$GITEA_TOKEN" ;;
  *) exit 1 ;;
esac
EOF
  chmod 0700 .gitea-askpass.sh

  if (( repo_exists )) && [[ ! -d .git ]]; then
    if python3 -c \
      'import json,sys; repo=json.load(sys.stdin); sys.exit(0 if not repo.get("empty", False) else 1)' \
      <<<"$repo_json"; then
      # El repo ya tiene commits: se clona en un subdirectorio propio en lugar
      # de forzar o sobrescribir su historial.
      clone_url="$GITEA_LOCAL_URL/$GITEA_REPO_OWNER/$REPO_NAME.git"
      if [[ ! -d "$WORK_DIR/repository/.git" ]]; then
        GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0 \
          git clone "$clone_url" "$WORK_DIR/repository"
      fi
      cd "$WORK_DIR/repository"
      GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0 \
        git pull --ff-only
    fi
  fi

  if [[ ! -d .git ]]; then
    git init -b main >/dev/null
  fi
  [[ "$(git symbolic-ref --short HEAD)" == "main" ]] \
    || die "el historial local debe estar en la rama main"
  git config user.name "TaskFlow Lab"
  git config user.email "taskflow-lab@localhost"
  remote_url="$GITEA_LOCAL_URL/$GITEA_REPO_OWNER/$REPO_NAME.git"
  if git remote get-url origin >/dev/null 2>&1; then
    [[ "$(git remote get-url origin)" == "$remote_url" ]] \
      || die "origin no coincide con el repositorio local esperado"
  else
    git remote add origin "$remote_url"
  fi

  git add -- .gitea/workflows/ci.yml .gitignore taskflow.py tests
  if git diff --cached --quiet; then
    git commit --allow-empty -m "chore: reejecutar CI Gitea local" >/dev/null
  else
    git commit -m "test: configurar CI Gitea local" >/dev/null
  fi
  head_sha="$(git rev-parse HEAD)"
  # La URL no contiene credenciales. El helper efímero las toma del entorno ya
  # cargado y nunca las escribe en .git/config ni en la línea de comandos.
  GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0 \
    git push --set-upstream origin main
  ok "push realizado; commit ${head_sha:0:12}"

  deadline=$((SECONDS + 180))
  run_record=""
  while (( SECONDS < deadline )); do
    runs_json="$(gitea_api GET "$repo_api_path/actions/runs?limit=50")" \
      || die "el push terminó, pero no se pudieron consultar los runs"
    run_record="$(python3 -c '
import json
import sys
head_sha = sys.argv[1]
data = json.load(sys.stdin)
runs = data.get("workflow_runs", data.get("runs", []))
for run in runs:
    if run.get("head_sha") == head_sha:
        fields = [
            str(run.get("id", "")),
            str(run.get("status", "")),
            str(run.get("conclusion") or ""),
            str(run.get("html_url") or ""),
        ]
        print("\t".join(fields))
        break
' "$head_sha" <<<"$runs_json")"
    if [[ -n "$run_record" ]]; then
      IFS=$'\t' read -r run_id run_status run_conclusion run_url <<< "$run_record"
      if [[ "$run_status" == "completed" ]]; then
        [[ "$run_conclusion" == "success" ]] \
          || die "el run $run_id terminó con conclusión '$run_conclusion' (${run_url:-sin URL})"
        LIVE_RUN_OK=1
        ok "run $run_id completado con success (${run_url:-URL no informada})"
        break
      fi
      echo "  Run $run_id: $run_status; esperando finalización..."
    else
      echo "  El run todavía no aparece en la API; esperando registro..."
    fi
    sleep 3
  done
  [[ "$LIVE_RUN_OK" == "1" ]] \
    || die "timeout esperando el run; verificá el runner ubuntu-latest en Gitea"
else
  echo "  Omitido (RUN_GITEA_LIVE=0): no se leyó gitea.env, ni hubo Git/red/API."
fi

step "Verificaciones"
fail=0
check_eq() {
  local description="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s (esperado=%s, actual=%s)\n' \
      "$description" "$expected" "$actual"
    fail=1
  fi
}

check_eq "los seis tests unitarios finalizaron correctamente" "$TESTS_OK" "1"
check_eq "workflow Gitea, triggers, runner, timeout y concurrency válidos" "$STATIC_OK" "1"
if [[ "$REQUIRE_ACTIONLINT" == "1" ]]; then
  check_eq "actionlint obligatorio ejecutado" "$ACTIONLINT_OK" "1"
fi
if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  check_eq "run real completado con success" "$LIVE_RUN_OK" "1"
fi
check_eq "el reporte local de unittest existe" \
  "$([[ -s "$WORK_DIR/test-results.txt" ]] && echo 1 || echo 0)" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
