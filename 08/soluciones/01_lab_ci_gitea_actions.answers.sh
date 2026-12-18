#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01 (08_app_integrador): CI del monorepo
#
# Local por defecto (sin red):
#   . corre pytest real de backend-api y audit-worker (con venv propio)
#   . compila el frontend con Vite (si hay npm)
#   . valida la estructura del workflow: 3 jobs, working-directory por
#     servicio, acciones permitidas, sin secretos impresos
#
# Live opt-in (RUN_GITEA_LIVE=1):
#   . crea/reutiliza taskflow-cicd-10-ci en Gitea, hace push y espera el run
#
# Nunca muestra GITEA_TOKEN ni contraseñas.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/01_lab_ci_gitea_actions.sh"
WORK_DIR="/tmp/lab-app-ci"
EXPECTED_WORK_DIR="/tmp/lab-app-ci"
OWNER="01_lab_ci_gitea_actions"
WORKFLOW="$WORK_DIR/.gitea/workflows/ci.yml"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
REPO_NAME="taskflow-cicd-10-ci"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
VENV="${VENV_DIR:-${TMPDIR:-/tmp}/venv-lab10-ci}"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
# kubectl/helm/actionlint viven en el directorio de herramientas del curso, que
# no está en el PATH de una shell no interactiva (systemd, CI, cron).
export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"
[[ "$RUN_GITEA_LIVE" == "0" || "$RUN_GITEA_LIVE" == "1" ]] || die "RUN_GITEA_LIVE debe ser 0 o 1"
command -v python3 >/dev/null 2>&1 || die "falta python3"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

step "Paso 0 — escenario"
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] || die "WORK_DIR debe ser un directorio real: $WORK_DIR"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de propiedad de este lab"
[[ -f "$WORKFLOW" ]] || { echo "  escenario incompleto: ejecutando el generador"; bash "$SETUP" >/dev/null; }
ok "escenario y marca de propiedad correctos"

step "Paso 1 — venv compartido para los tests"
if [[ ! -x "$VENV/bin/python" ]]; then
  python3 -m venv "$VENV"
fi
"$VENV/bin/pip" install -q --upgrade pip >/dev/null 2>&1 || true

step "Paso 2 — pytest real de cada servicio Python"
for svc in backend-api audit-worker; do
  d="$WORK_DIR/app/$svc"
  [[ -f "$d/requirements.txt" ]] || die "falta $d/requirements.txt"
  # Se instalan las deps en el venv compartido y se corre el pytest del propio
  # servicio (usa su pytest.ini y su carpeta tests/).
  "$VENV/bin/pip" install -q -r "$d/requirements.txt" >/dev/null 2>&1
  out="$( cd "$d" && "$VENV/bin/python" -m pytest -q 2>&1 )" || {
    printf '%s\n' "$out" | tail -15; die "los tests de $svc fallaron"; }
  summary="$(printf '%s\n' "$out" | grep -Eo '[0-9]+ passed' | head -1)"
  ok "$svc: ${summary:-tests OK}"
done

step "Paso 3 — build del frontend (si hay npm)"
if command -v npm >/dev/null 2>&1; then
  ( cd "$WORK_DIR/app/frontend" && npm install --no-audit --no-fund --silent >/dev/null 2>&1 \
      && npm run build >/dev/null 2>&1 )
  if [[ -f "$WORK_DIR/app/frontend/dist/index.html" ]]; then
    ok "frontend compilado (dist/index.html)"
  else
    check "frontend compilado" false
  fi
else
  warn "npm no disponible: se omite el build del frontend (igual que el job de CI)"
fi

step "Paso 4 — estructura del workflow"
python3 - "$WORKFLOW" <<'PY'
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8")
fail = 0

def ok(msg): print(f"    \033[32mOK:\033[0m {msg}")
def bad(msg):
    global fail
    print(f"    \033[31mFALLA:\033[0m {msg}"); fail = 1

# 1) Los tres jobs existen.
for job in ("backend:", "audit:", "frontend:"):
    if f"\n  {job}" in text:
        ok(f"job presente: {job.rstrip(':')}")
    else:
        bad(f"falta el job {job.rstrip(':')}")

# 2) Cada job Python declara su working-directory.
for svc in ("app/backend-api", "app/audit-worker", "app/frontend"):
    if f"working-directory: {svc}" in text:
        ok(f"working-directory {svc}")
    else:
        bad(f"falta working-directory {svc}")

# 3) Los tests se ejecutan con pytest en los dos servicios Python.
if text.count("pytest") >= 2:
    ok("pytest invocado en backend y audit")
else:
    bad("pytest no se invoca en ambos servicios")

# 4) Sin filtraciones de secretos ni comandos peligrosos.
for bad_token in ("printenv", "set -x", "secrets.GITEA_TOKEN", "secrets.GITHUB_TOKEN"):
    if bad_token in text:
        bad(f"el workflow contiene algo riesgoso: {bad_token}")
ok("sin impresión de secretos ni set -x")

# 5) Concurrencia con cancel-in-progress (evita runs viejos pisando nuevos).
if "cancel-in-progress: true" in text:
    ok("concurrencia con cancel-in-progress")
else:
    bad("falta cancel-in-progress: true")

sys.exit(1 if fail else 0)
PY

step "Paso 5 — actionlint (si está; se ignoran los falsos positivos de Gitea)"
if command -v actionlint >/dev/null 2>&1; then
  lint_out="$(actionlint "$WORKFLOW" 2>&1 || true)"
  # actionlint es de GitHub: marca 'builtin:checkout' y 'gitea.*' como
  # desconocidos. Filtramos sólo esos dos casos.
  real="$(printf '%s\n' "$lint_out" \
    | grep -vE 'builtin:checkout|undefined variable "gitea"' \
    | grep -E 'error|invalid|syntax' || true)"
  if [[ -z "$real" ]]; then
    ok "actionlint sin errores reales (sólo avisos de Gitea)"
  else
    printf '%s\n' "$real"
    check "actionlint sin errores reales" false
  fi
else
  warn "actionlint no disponible: se omite la validación de sintaxis extendida"
fi

# ---------------------------------------------------------------------------
if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  step "Paso 6 — LIVE: publicar en Gitea y esperar el run real"
  [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] \
    || die "RUN_GITEA_LIVE=1 requiere $RUNTIME_ENV"
  set -a
  # shellcheck source=/dev/null
  source "$RUNTIME_ENV"
  set +a
  for name in GITEA_ADMIN_USER GITEA_ADMIN_PASSWORD GITEA_TOKEN GITEA_LOCAL_URL GITEA_REPO_OWNER; do
    [[ -n "${!name:-}" ]] || die "falta $name en $RUNTIME_ENV"
  done
  command -v git >/dev/null 2>&1 || die "falta git"

  gitea_api() {
    local method="$1" path="$2" body="${3:-}" allow_404="${4:-0}"
    GITEA_API_METHOD="$method" GITEA_API_PATH="$path" \
    GITEA_API_BODY="$body" GITEA_API_ALLOW_404="$allow_404" \
      python3 <<'PY'
import os, sys, urllib.error, urllib.request
method = os.environ["GITEA_API_METHOD"]; path = os.environ["GITEA_API_PATH"]
body = os.environ["GITEA_API_BODY"]; allow_404 = os.environ["GITEA_API_ALLOW_404"] == "1"
url = os.environ["GITEA_LOCAL_URL"].rstrip("/") + "/api/v1" + path
data = body.encode() if body else None
req = urllib.request.Request(url, data=data, method=method)
req.add_header("Accept", "application/json")
req.add_header("Authorization", "token " + os.environ["GITEA_TOKEN"])
if data is not None: req.add_header("Content-Type", "application/json")
try:
    with urllib.request.urlopen(req, timeout=15) as r:
        sys.stdout.buffer.write(r.read())
except urllib.error.HTTPError as e:
    e.read(); e.close()
    if e.code == 404 and allow_404: raise SystemExit(4)
    print(f"ERROR: Gitea API {method} {path} HTTP {e.code}", file=sys.stderr); raise SystemExit(1)
except (urllib.error.URLError, TimeoutError, OSError):
    print(f"ERROR: no se pudo {method} {path}", file=sys.stderr); raise SystemExit(1)
PY
  }

  repo_path="/repos/$GITEA_REPO_OWNER/$REPO_NAME"
  if gitea_api GET "$repo_path" "" 1 >/dev/null; then
    echo "  el repo $REPO_NAME ya existe; se reutiliza"
  else
    gitea_api POST "/user/repos" \
      "{\"name\":\"$REPO_NAME\",\"private\":true,\"auto_init\":false,\"default_branch\":\"main\"}" \
      >/dev/null || die "no se pudo crear $REPO_NAME"
    echo "  repo $REPO_NAME creado"
  fi
  gitea_api PATCH "$repo_path" '{"has_actions":true}' >/dev/null \
    || die "no se pudieron habilitar Actions"

  cat <<'ASKPASS' > "$WORK_DIR/.gitea-askpass.sh"
#!/usr/bin/env bash
case "${1:-}" in
  Username*) printf '%s\n' "$GITEA_ADMIN_USER" ;;
  Password*) printf '%s\n' "$GITEA_TOKEN" ;;
  *) exit 1 ;;
esac
ASKPASS
  chmod 0700 "$WORK_DIR/.gitea-askpass.sh"

  (
    cd "$WORK_DIR"
    [[ -d .git ]] || git init -b main >/dev/null
    git config user.name "TaskFlow Lab"
    git config user.email "taskflow-lab@localhost"
    remote_url="$GITEA_LOCAL_URL/$GITEA_REPO_OWNER/$REPO_NAME.git"
    if git remote get-url origin >/dev/null 2>&1; then
      git remote set-url origin "$remote_url"
    else
      git remote add origin "$remote_url"
    fi
    git add -A
    if git diff --cached --quiet; then
      git commit --allow-empty -m "chore: reejecutar CI" >/dev/null
    else
      git commit -m "test: CI del monorepo" >/dev/null
    fi
    # El repo remoto puede tener commits de una corrida anterior. Primero se
    # intenta integrar con rebase (sin perder nada). Si hay conflicto, se
    # reescribe el remoto del LAB (repo descartable, no el repo real) con
    # --force-with-lease, que aborta si alguien más empujó entre medio.
    GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0 \
      git fetch origin main >/dev/null 2>&1 || true
    push_args=(--set-upstream origin main)
    if git rev-parse --verify origin/main >/dev/null 2>&1; then
      if ! GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0 \
             git rebase origin/main >/dev/null 2>&1; then
        git rebase --abort 2>/dev/null || true
        echo "  el historial remoto diverge; se reescribe el repo del lab"
        push_args=(--force-with-lease --set-upstream origin main)
      fi
    fi
    GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0 \
      git push "${push_args[@]}" >/dev/null 2>&1 \
      || die "git push falló (¿credenciales del runtime?)"
  )
  head_sha="$(git -C "$WORK_DIR" rev-parse HEAD)"
  ok "push realizado; commit ${head_sha:0:12}"

  deadline=$((SECONDS + 240))
  run_ok=0
  while (( SECONDS < deadline )); do
    runs_json="$(gitea_api GET "$repo_path/actions/runs?limit=50" || true)"
    rec="$(python3 -c '
import json, sys
sha = sys.argv[1]
data = json.load(sys.stdin)
for run in data.get("workflow_runs", data.get("runs", [])):
    if run.get("head_sha") == sha:
        print("\t".join([str(run.get("id","")), str(run.get("status","")),
                         str(run.get("conclusion") or ""), str(run.get("html_url") or "")]))
        break
' "$head_sha" <<<"$runs_json")"
    if [[ -n "$rec" ]]; then
      IFS=$'\t' read -r rid rstatus rconcl rurl <<< "$rec"
      if [[ "$rstatus" == "completed" ]]; then
        if [[ "$rconcl" == "success" ]]; then
          ok "run $rid success (${rurl:-sin URL})"; run_ok=1; break
        else
          die "run $rid terminó con '$rconcl' (${rurl:-sin URL})"
        fi
      fi
      echo "  run $rid: $rstatus; esperando..."
    else
      echo "  esperando que aparezca el run..."
    fi
    sleep 3
  done
  [[ "$run_ok" == "1" ]] || die "timeout esperando el run (¿runner online?)"
else
  step "Paso 6 — LIVE omitido (RUN_GITEA_LIVE=0)"
  warn "para ver el run real en Gitea: RUN_GITEA_LIVE=1 bash $0"
fi

echo
if (( fail )); then
  printf '\033[31mRESULTADO: hubo fallas\033[0m\n'; exit 1
fi
printf '\033[32mRESULTADO: todas las verificaciones OK\033[0m\n'
printf '\033[32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m\n'
