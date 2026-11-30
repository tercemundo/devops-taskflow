#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 03: stash, recuperación de trabajo y worktree
# Módulo: 01_git
#
# Uso:   bash soluciones/01_git/03_stash_worktree_flujo_paralelo.answers.sh
#
# Ejecuta la solución completa de forma no interactiva y al final imprime
# las verificaciones. Si el escenario no existe, corre el setup solo.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/01_git/03_stash_worktree_flujo_paralelo.sh"
WORK_DIR="/tmp/lab-git-stash"
REPO="$WORK_DIR/taskflow-web"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 0 — estado inicial (trabajo en curso sin commitear)"
git status -s

step "Paso 1 — guardar TODO en un stash (-u incluye no trackeados)"
git stash push -u -m "wip: dashboard en curso"
ok "stash creado"

step "Paso 2 — working tree limpio, stash visible"
git status -s
git stash list

step "Paso 3 — arreglar el bug de promedio() en main"
git switch main
git switch -c hotfix/promedio
python3 - <<'PY'
from pathlib import Path
p = Path("stats.py")
s = p.read_text()
s = s.replace("len(valores) + 1", "len(valores)")
p.write_text(s)
PY
git commit -am "fix(stats): corregir division del promedio"
git switch main
git merge --no-ff hotfix/promedio -m "Merge branch hotfix/promedio"
python3 - <<'PY'
from stats import promedio
valor = promedio([10, 20, 30])
assert valor == 20, f"esperaba 20, obtuve {valor}"
print("test promedio -> OK (20)")
PY

step "Paso 4 — recuperar el trabajo en curso con stash pop"
git switch feature/nuevo-dashboard
git stash pop
git status -s

step "Paso 5 — inspeccionar el stash sin restaurarlo (ya vacío, sólo informativo)"
git stash show -p "stash@{0}" 2>/dev/null || echo "(el stash ya se consumió en el pop: esto es normal)"

step "Paso 6 — git worktree para preparar release/v1 en paralelo"
git worktree add -b release/v1 "$WORK_DIR/release-v1" main
(
  cd "$WORK_DIR/release-v1"
  printf '## Cambios de release\n- fix de promedio incluido\n' >> README.md
  git commit -am "docs(release): notas de la version v1"
)
git worktree list

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el stash quedó vacío"              '[[ -z "$(git stash list)" ]]'
check "app.py contiene la función dashboard" 'grep -q "def dashboard" app.py'
check "config.local.yaml fue restaurado"      '[[ -f config.local.yaml ]]'
check "stats.py en main ya no tiene el +1"    '! git show main:stats.py | grep -q "len(valores) + 1"'
check "main tiene el merge del hotfix"        'git log --oneline main | grep -q "Merge branch hotfix/promedio"'
check "el worktree release/v1 existe"          '[[ -d "$WORK_DIR/release-v1" ]]'
check "release/v1 tiene su propio commit"     'git -C "$WORK_DIR/release-v1" log --oneline -1 | grep -q "docs(release)"'
check "la rama feature no perdió su rama"     'git rev-parse --verify feature/nuevo-dashboard >/dev/null'
check "el fix de stats está en main"           'git log --oneline main | grep -q "fix(stats)"'
check "lo único pendiente es el WIP esperado (app.py + config.local.yaml)" '[[ -z "$(git status --porcelain | grep -vE "^( M app\.py|\?\? config\.local\.yaml)$")" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
