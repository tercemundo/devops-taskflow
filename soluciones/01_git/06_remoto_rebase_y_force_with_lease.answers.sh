#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 06: remote, tracking, push rechazado,
#                                 rebase de conflictos y --force-with-lease
# Módulo: 01_git
#
# Uso:   bash soluciones/01_git/06_remoto_rebase_y_force_with_lease.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/01_git/06_remoto_rebase_y_force_with_lease.sh"
WORK_DIR="/tmp/lab-git-remote"
DEV_A="$WORK_DIR/devA"
DEV_B="$WORK_DIR/devB"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$DEV_B/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi

step "Paso 1 — estado de DevB respecto del remoto"
cd "$DEV_B"
git remote -v
git fetch origin
git status -sb
git branch -vv

step "Paso 2 — commit local y push rechazado (non-fast-forward)"
printf 'Cambio de DevB.\n' >> README.md
git commit -am "feat(devB): agregar seccion de DevB"
set +e
git push origin main
PUSH_RC=$?
set -e
echo "exit code del push: $PUSH_RC (distinto de 0 = rechazado, como se esperaba)"
[[ $PUSH_RC -ne 0 ]] && ok "push rechazado por detrás de su contraparte" || echo "    AVISO: el push no fue rechazado"

step "Paso 3 — integrar con pull --rebase y resolver el conflicto"
set +e
git pull --rebase origin main
PULL_RC=$?
set -e
echo "exit code del pull --rebase: $PULL_RC (128/conflicto = esperado)"

if [[ -f README.md ]] && grep -q '<<<<<<<' README.md; then
  echo "conflictos detectados en README.md; resolviendo conservando AMBOS cambios:"
  python3 - <<'PY'
from pathlib import Path
p = Path("README.md")
texto = """# taskflow
Cambio de DevA.
Cambio de DevB.
"""
p.write_text(texto)
PY
  cat README.md
  git add README.md
  GIT_EDITOR=true git rebase --continue
  ok "rebase completado tras resolver el conflicto"
else
  echo "    AVISO: no hubo conflictos marcados (esto puede pasar si git unificó solo)"
fi

git push origin main
ok "push aceptado"

step "Paso 4 — reescribir historia local y usar --force-with-lease"
git commit --amend --no-edit
set +e
git push origin main
PUSH2_RC=$?
set -e
echo "exit code del push tras amend: $PUSH2_RC (esperado: rechazado)"
[[ $PUSH2_RC -ne 0 ]] && ok "push rechazado de nuevo" || echo "    AVISO: el push salió sin rechazo"
git push --force-with-lease origin main
ok "push --force-with-lease aceptado (seguro: sólo si nadie más avanzó)"

step "Paso 5 — estado final de ambos clones"
git branch -vv
git log --oneline --graph --all
echo "--- DevA respecto del remoto ---"
git -C "$DEV_A" fetch origin --quiet && git -C "$DEV_A" status -sb
echo "--- remoto ---"
git -C "$WORK_DIR/project.git" log --oneline -5

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "README tiene AMBAS líneas"          'grep -q "Cambio de DevA." README.md && grep -q "Cambio de DevB." README.md'
check "sin marcadores de conflicto"        '! grep -q "<<<<<<<\|>>>>>>>" README.md'
check "el upstream está configurado"       'git rev-parse --abbrev-ref --symbolic-full-name @{u} | grep -q origin/main'
check "DevB ya no está por detrás del remoto" '! git status -sb | grep -q "behind"'
check "no quedan cambios locales"          '[[ -z "$(git status --porcelain)" ]]'
check "existe rama main"                    'git rev-parse --verify main >/dev/null'
check "ambos cambios están en el remoto"    'git -C "$WORK_DIR/project.git" log --format=%B -3 | grep -q "DevB" && git -C "$WORK_DIR/project.git" log --format=%B -3 | grep -q "DevA"'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
