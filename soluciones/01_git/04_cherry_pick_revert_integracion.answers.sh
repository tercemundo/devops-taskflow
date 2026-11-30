#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 04: cherry-pick, revert e integración selectiva
# Módulo: 01_git
#
# Uso:   bash soluciones/01_git/04_cherry_pick_revert_integracion.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/01_git/04_cherry_pick_revert_integracion.sh"
REPO="/tmp/lab-git-cherry/taskflow-ranking"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 0 — historial de partida (main vs fix/ranking)"
git log --oneline --graph --all

step "Paso 1 — cherry-pick SÓLO del commit de fix (el de docs NO pasa a main)"
FIX=$(git rev-list --reverse fix/ranking ^main | head -1)
echo "commit a aplicar: $FIX"
git cherry-pick "$FIX"
ok "cherry-pick aplicado en main"

step "Paso 2 — verificar que el commit de docs NO vino"
if [[ -d docs ]]; then
  echo "    FALLA: docs/ranking.md apareció en main"
else
  ok "docs/ranking.md NO existe en main (correcto)"
fi
git show --stat HEAD

step "Paso 3 — revert público del commit con credencial (sin reset --hard)"
BAD=$(git log --format=%H --grep="notificador" -1)
echo "commit a revertir: $BAD"
git revert --no-edit "$BAD"
ok "revert creado: $(git log --oneline -1)"

step "Paso 4 — el token sigue en el HISTORIAL pero no en el ÁRBOL"
echo "ocurrencias de 'ghp_' en el historial: $(git log -p --all | grep -c 'ghp_' || true)"
if grep -R "ghp_" . --exclude-dir=.git 2>/dev/null | grep -q .; then
  echo "    FALLA: sigue habiendo token en el working tree"
else
  ok "no hay token en el working tree actual"
fi

step "Paso 5 — historial final"
git log --oneline --graph --all
git status

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "ranking.py quedó con el fix de peso"     'grep -q "peso" ranking.py'
check "el commit de docs NO está en main"       '! git log main --oneline | grep -q "docs: agregar documentacion"'
check "notifier.py fue eliminado del árbol"     '[[ ! -f notifier.py ]]'
check "existe un commit 'Revert' en main"       'git log main --oneline | grep -qi "^.* Revert"'
check "el historial de fix/ranking quedó intacto" 'git rev-parse --verify fix/ranking >/dev/null'
check "working tree limpio"                     '[[ -z "$(git status --porcelain)" ]]'
check "HEAD no está en una rama rota"           'git symbolic-ref -q HEAD >/dev/null'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
