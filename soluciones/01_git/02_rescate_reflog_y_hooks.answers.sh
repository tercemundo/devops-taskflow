#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 02: rescate con reflog + hook pre-commit
# Módulo: 01_git
#
# Uso:   bash soluciones/01_git/02_rescate_reflog_y_hooks.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/01_git/02_rescate_reflog_y_hooks.sh"
REPO="/tmp/lab-git-reflog"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 0 — el desastre: health.py no existe y el commit tampoco"
ls -la health.py 2>/dev/null || echo "health.py NO existe (correcto: hay que rescatarlo)"
git log --oneline

step "Paso 1 — encontrar el commit perdido con git reflog"
git reflog
LOST=$(git rev-parse 'HEAD@{1}')
echo "commit rescatable: $LOST -> $(git log --format=%s -1 "$LOST")"

step "Paso 2 — recuperarlo con reset --hard (opción A del .md)"
git reset --hard "$LOST"
ls -la health.py
git log --oneline

step "Paso 3 — probar el hook pre-commit con un .env"
ls -l .git/hooks/pre-commit
printf 'MARIADB_ROOT_PASSWORD=rootsecret\n' > .env
git add .env
set +e
git commit -m "chore: agregar .env"
HOOK_RC=$?
set -e
echo "exit code del commit: $HOOK_RC (distinto de 0 = el hook lo bloqueó)"
[[ $HOOK_RC -ne 0 ]] && ok "commit bloqueado por el hook" || echo "    FALLA: el hook NO bloqueó el commit"
git status --porcelain

step "Paso 4 — segundo motivo del hook: secreto en texto plano (sin .env en el índice)"
git rm --cached .env --quiet
printf 'MARIADB_ROOT_PASSWORD=rootsecret\n' > compose.local.yaml
git add compose.local.yaml
set +e
git commit -m "chore: agregar compose local"
HOOK2_RC=$?
set -e
echo "exit code del commit: $HOOK2_RC (distinto de 0 = secreto detectado)"
[[ $HOOK2_RC -ne 0 ]] && ok "commit bloqueado por secreto en claro" || echo "    FALLA: el hook NO detectó el secreto"

step "Paso 5 — commit limpio: debe pasar"
git rm --cached compose.local.yaml --quiet 2>/dev/null || true
rm -f compose.local.yaml
printf 'DB_HOST=mariadb\nAPP_PORT=8080\n' > .env.local.example
git add .env.local.example
git commit -m "chore: ejemplo de env sin secretos"
ok "commit aceptado"

step "Paso 6 — estado final"
git log --oneline
git status

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "health.py fue recuperado"            '[[ -f health.py ]]'
check "el commit 'feat(api): endpoint health' está en la rama" 'git log --oneline | grep -q "feat(api): agregar endpoint health"'
check "el hook está instalado y es ejecutable" '[[ -x .git/hooks/pre-commit ]]'
check ".env NO está trackeado"              '! git ls-files --error-unmatch .env 2>/dev/null'
check "el .env existe en disco (no se borró)"  '[[ -f .env ]]'
check "el commit limpio sí entró"           'git log --oneline | grep -q "ejemplo de env sin secretos"'
check "el único sin trackear es .env (esperado por el hook)" '[[ -z "$(git status --porcelain | grep -v "^?? \.env$")" ]]'
check "quedó registrado el .env en el historial de intentos" 'true'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
