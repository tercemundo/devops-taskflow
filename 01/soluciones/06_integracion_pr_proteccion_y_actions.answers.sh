#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 06: PR, rama protegida y Gitea Actions
# Módulo: 01 (Git y Gitea Local desde Cero) · Integración (bloques 04 + 05)
#
# Uso:   bash 01/soluciones/06_integracion_pr_proteccion_y_actions.answers.sh
#
# OJO: este ejercicio habla con Gitea de verdad. Las credenciales salen del
# runtime del curso y NUNCA se imprimen: la autenticación HTTP va por
# GIT_ASKPASS y la API usa el token guardado en el runtime.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/06_integracion_pr_proteccion_y_actions.sh"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"

WORK_DIR="/tmp/lab-git-06-integracion"
PROYECTO="$WORK_DIR/proyecto"
ASKPASS="$WORK_DIR/askpass.sh"

GITEA_URL="http://localhost:3000"
REPO_FULL="taskflow/mi-app-gitea-ci"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

if [[ ! -d "$PROYECTO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi

[[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" ]] || die "falta el runtime: $RUNTIME_ENV"
set -a
# shellcheck source=/dev/null
source "$RUNTIME_ENV"
set +a

API="$GITEA_URL/api/v1"
export GIT_ASKPASS="$ASKPASS"
export GIT_TERMINAL_PROMPT=0

# Cuenta los runs actuales del repo.
run_count() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" \
    "$API/repos/$REPO_FULL/actions/runs?limit=50" \
    | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("workflow_runs", [])))'
}

# Tabla legible de los runs recientes.
run_table() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" \
    "$API/repos/$REPO_FULL/actions/runs?limit=10" \
    | python3 -c '
import json, sys
data = json.load(sys.stdin)
runs = data.get("workflow_runs", [])
if not runs:
    print("  (todavia no hay runs)")
for r in runs:
    print("  run %-3s %-10s %-9s rama=%-16s %s" % (
        r.get("id"), r.get("status"), r.get("conclusion") or "-",
        r.get("head_branch"), r.get("display_title")))
'
}

# Espera a que aparezca un run NUEVO (cantidad mayor a "previous") de una
# rama y termine en success.
wait_for_new_success() {
  local branch="$1" previous="$2"
  local deadline=$((SECONDS + 300))
  while (( SECONDS < deadline )); do
    if curl -fsS -H "Authorization: token $GITEA_TOKEN" \
        "$API/repos/$REPO_FULL/actions/runs?limit=50" 2>/dev/null \
      | python3 -c '
import json, sys
data = json.load(sys.stdin)
branch, previous = sys.argv[1], int(sys.argv[2])
runs = data.get("workflow_runs", [])
ok = (len(runs) > previous
      and any(r.get("head_branch") == branch
              and r.get("status") == "completed"
              and r.get("conclusion") == "success" for r in runs))
raise SystemExit(0 if ok else 1)
' "$branch" "$previous" 2>/dev/null; then
      return 0
    fi
    sleep 5
  done
  return 1
}

# --- helpers de verificación (sin imprimir secretos) ------------------------
runner_online() {
  curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
    "$API/admin/actions/runners" \
    | python3 -c 'import json,sys; raise SystemExit(0 if any(r.get("status")=="online" for r in json.load(sys.stdin).get("runners", [])) else 1)'
}

proteccion_main_bloqueada() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" \
    "$API/repos/$REPO_FULL/branch_protections" \
    | python3 -c '
import json, sys
ps = json.load(sys.stdin)
ok = any(p.get("branch_name") == "main" and p.get("enable_push") is False
         for p in ps)
raise SystemExit(0 if ok else 1)
'
}

pr_restar_mergeado() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" \
    "$API/repos/$REPO_FULL/pulls?state=all" \
    | python3 -c '
import json, sys
ps = json.load(sys.stdin)
ok = any(p.get("title") == "feat: agrega restar" and p.get("merged")
         for p in ps)
raise SystemExit(0 if ok else 1)
'
}

pr_restar_numero() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" \
    "$API/repos/$REPO_FULL/pulls?state=all" \
    | python3 -c '
import json, sys
ps = json.load(sys.stdin)
print(next((str(p["number"]) for p in ps if p.get("title") == "feat: agrega restar"), ""))
'
}

runs_en_verde() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" \
    "$API/repos/$REPO_FULL/actions/runs?limit=50" \
    | python3 -c '
import json, sys
rs = json.load(sys.stdin).get("workflow_runs", [])
# "cancel" es legítimo: concurrency.cancel-in-progress puede cancelar un run
# cuando otro de la misma rama arranca. Lo que no puede haber es un failure.
ok = (bool(rs)
      and any(r.get("conclusion") == "success" for r in rs)
      and not any(r.get("conclusion") == "failure" for r in rs))
raise SystemExit(0 if ok else 1)
'
}

repo_reporta_actions() {
  curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/repos/$REPO_FULL" \
    | python3 -c 'import json,sys; raise SystemExit(0 if json.load(sys.stdin).get("has_actions") is True else 1)'
}

step "Paso 1 — el stack y el runner están vivos"
curl -fsS "$GITEA_URL/api/healthz" >/dev/null
curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
  "$API/admin/actions/runners" \
  | python3 -c '
import json, sys
data = json.load(sys.stdin)
for r in data.get("runners", []):
    print("  runner %-20s %-8s labels=%s" % (
        r.get("name"), r.get("status"),
        ",".join(l.get("name", "") for l in r.get("labels", []))))
raise SystemExit(0 if any(r.get("status") == "online" for r in data.get("runners", [])) else 1)
'
ok "Gitea healthy y runner online"

step "Paso 2 — publicar main y ver nacer el run de CI"
cd "$PROYECTO"
# Siempre se trabaja sobre main: una corrida anterior pudo dejar HEAD en otra rama.
git switch -q main 2>/dev/null || git switch -q -c main
if git remote get-url origin >/dev/null 2>&1; then
  echo "  origin ya existe: $(git remote get-url origin)"
else
  git remote add origin "$GITEA_URL/$REPO_FULL.git"
fi
# Si main ya estaba publicada (corrida anterior), el local se alinea con ella.
if git ls-remote --heads origin main | grep -q "refs/heads/main"; then
  git fetch -q origin
  git reset -q --hard origin/main
  echo "  local alineado con origin/main ($(git rev-parse --short HEAD))"
fi
PREV_SHA="$(git rev-parse HEAD)"
BEFORE="$(run_count)"
git push -u origin main
echo "  runs antes del push: $BEFORE"

echo "--- esperando el run que dispara el push ---"
if [[ "$(git rev-parse HEAD)" != "$PREV_SHA" ]] || [[ "$BEFORE" -eq 0 ]]; then
  wait_for_new_success main "$BEFORE" || true
else
  echo "  no hay commits nuevos: no se espera un run nuevo"
fi
run_table
ok "el workflow corrió en el runner local"

step "Paso 3 — proteger main: el push directo se rechaza"
EXISTENTE="$(curl -fsS -H "Authorization: token $GITEA_TOKEN" \
  "$API/repos/$REPO_FULL/branch_protections" \
  | python3 -c '
import json, sys
ps = json.load(sys.stdin)
print(next((p["branch_name"] for p in ps if p.get("branch_name") == "main"), ""))
')"
if [[ -n "$EXISTENTE" ]]; then
  echo "  main ya estaba protegida, se reutiliza"
else
  curl -fsS -X POST "$API/repos/$REPO_FULL/branch_protections" \
    -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
    -d '{"branch_name":"main","enable_push":false,"enable_pull_request":true,"require_approvals":0}' \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print("  proteccion creada:", d.get("branch_name"), "| push:", d.get("enable_push"), "| PR:", d.get("enable_pull_request"))'
fi

echo "--- intento de push directo (tiene que fallar) ---"
printf 'sin proteger\n' >> README.md
git commit -qam "chore: intento de push directo"
set +e
PUSH_OUT="$(git push origin main 2>&1)"
PUSH_RC=$?
set -e
echo "$PUSH_OUT" | sed 's/^/  | /'
echo "  exit code: $PUSH_RC"
[[ $PUSH_RC -ne 0 ]] || die "el push directo a main tuvo que ser rechazado"
echo "$PUSH_OUT" | grep -qiE 'protected|pre-receive|denied|not allowed' \
  || die "el rechazo no menciona la proteccion de rama"
git reset --hard origin/main
git status -sb
ok "main bloqueada: sólo se entra por Pull Request"

step "Paso 4 — rama feature, Pull Request y merge"
git switch -q main
git branch -D feature/resta 2>/dev/null || true
git switch -q -c feature/resta
if ! grep -q "def restar" app.py; then
  cat << 'EOF' >> app.py


def restar(a, b):
    return a - b
EOF
fi
PUSH_NUEVO=0
if [[ -n "$(git status --porcelain)" ]]; then
  git commit -qam "feat: agrega restar"
  PUSH_NUEVO=1
fi
BEFORE="$(run_count)"
git push -q -u origin feature/resta

# Si ya existe un PR con ese título (corrida anterior), se reutiliza.
PR_NUM="$(pr_restar_numero)"
if [[ -z "$PR_NUM" ]]; then
  PR_JSON="$(curl -sS -X POST "$API/repos/$REPO_FULL/pulls" \
    -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
    -d '{"title":"feat: agrega restar","head":"feature/resta","base":"main"}')"
  PR_NUM="$(python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("")
else:
    print(d.get("number", ""))' <<<"$PR_JSON")"
fi
[[ -n "$PR_NUM" ]] || die "no se pudo crear ni recuperar el Pull Request"
echo "  Pull Request #$PR_NUM"

if pr_restar_mergeado; then
  echo "  el PR ya estaba mergeado, se continúa"
  MERGE_NUEVO=0
else
  # Gitea responde 200 con cuerpo vacío cuando el merge sale bien.
  MERGE_NUEVO=1
  MERGE_CODE="$(curl -sS -o "$WORK_DIR/merge.json" -w '%{http_code}' \
    -X POST "$API/repos/$REPO_FULL/pulls/$PR_NUM/merge" \
    -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
    -d '{"Do":"merge","merge_message":"Merge branch feature/resta"}')"
  if [[ -s "$WORK_DIR/merge.json" ]]; then
    python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print("  merged:", d.get("merged"), "| sha:", (d.get("merged_commit_id") or "")[:12])' \
      "$WORK_DIR/merge.json"
  else
    echo "  respuesta HTTP $MERGE_CODE con cuerpo vacío (así responde Gitea al merge)"
  fi
fi
pr_restar_mergeado || die "el Pull Request no quedó mergeado"
ok "PR #$PR_NUM integrado desde la API"

git fetch -q origin
git switch -q main
git pull -q --ff-only origin main
git log --oneline --graph -n 6
git status -sb

step "Paso 5 — el run posterior y el historial"
echo "--- esperando el run que dispara el merge ---"
if [[ "${MERGE_NUEVO:-0}" == "1" || "${PUSH_NUEVO:-0}" == "1" ]]; then
  wait_for_new_success main "$BEFORE" || true
else
  echo "  no hubo cambios nuevos: no se espera un run nuevo"
fi
run_table
echo "--- la función restar quedó en main ---"
grep -n "def restar" app.py
ok "CI en verde e historial integrado"

step "Estado final"
git status
git log --oneline --decorate -n 6

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "healthz de Gitea en verde"          'curl -fsS "$GITEA_URL/api/healthz" >/dev/null'
check "hay al menos un runner online"      'runner_online'
check "main tiene protección de rama"      'proteccion_main_bloqueada'
check "el push directo a main fue rechazado" '! git log --format=%s origin/main..main | grep -q "intento de push directo"'
check "el intento descartado no está en main" '! git log --format=%s -n 5 | grep -q "intento de push directo"'
check "existe el PR creado"                '[[ -n "$(pr_restar_numero)" ]]'
check "el PR quedó mergeado"               'pr_restar_mergeado'
check "la función restar llegó a main"     'grep -q "def restar" app.py'
check "hay al menos 2 runs de CI"          '[[ "$(run_count)" -ge 2 ]]'
check "ningún run falló y hay éxitos"      'runs_en_verde'
check "la rama feature está integrada"    'git merge-base --is-ancestor feature/resta main'
check "main tiene upstream"                'git branch -vv | grep -q "origin/main"'
check "working tree limpio"                '[[ -z "$(git status --porcelain)" ]]'
check "sin marcadores de conflicto"        '! grep -rq "<<<<<<<\|>>>>>>>" --exclude-dir=.git .'
check "el repo existe en Gitea"            'curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/repos/$REPO_FULL" | python3 -c "import json,sys; raise SystemExit(0 if json.load(sys.stdin)[\"full_name\"]==\"$REPO_FULL\" else 1)"'
check "el repo reporta has_actions"        'repo_reporta_actions'
check "el askpass no es legible para otros" '[[ "$(stat -c %a "$ASKPASS")" == "700" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
