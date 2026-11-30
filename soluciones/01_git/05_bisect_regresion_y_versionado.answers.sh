#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 05: git bisect + versionado semver con tags
# Módulo: 01_git
#
# Uso:   bash soluciones/01_git/05_bisect_regresion_y_versionado.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/01_git/05_bisect_regresion_y_versionado.sh"
REPO="/tmp/lab-git-bisect/taskflow-calc"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 0 — los tests fallan en HEAD"
set +e
./run_tests.sh
TESTS_RC=$?
set -e
echo "exit code de los tests: $TESTS_RC (0 = pasan)"
[[ $TESTS_RC -ne 0 ]] && ok "los tests fallan, hay regresión" || { echo "    AVISO: los tests pasan en HEAD"; }

ORIG=$(git rev-parse HEAD)

step "Paso 1 — localizar el commit culpable con git bisect run"
GOOD=$(git rev-list --reverse HEAD | sed -n 3p)
echo "commit bueno de referencia: $GOOD ($(git log --oneline -1 "$GOOD"))"
set +e
git bisect start HEAD "$GOOD"
git bisect run ./run_tests.sh
BISECT_RC=$?
set -e
echo "exit code de 'git bisect run': $BISECT_RC"
BAD=$(git rev-parse HEAD)
echo "primer commit malo: $BAD"
git bisect view --stat 2>/dev/null | head -20 || true

step "Paso 2 — salir del bisect"
git bisect reset
echo "volvimos a: $(git log --oneline -1)"

step "Paso 3 — corregir el bug en main"
python3 - <<'PY'
from pathlib import Path
p = Path("calc.py")
s = p.read_text()
assert "int(a) * int(b)" in s, "no se encontró la línea a corregir"
s = s.replace("int(a) * int(b)", "a * b")
p.write_text(s)
PY
git commit -am "fix(calc): eliminar truncamiento en mul"
./run_tests.sh

step "Paso 4 — versionado con tag anotado (semver)"
git tag -a v1.1.0 -m "v1.1.0: fix de mul y soporte de multiplicacion"
git tag -n
echo "git describe -> $(git describe --tags)"
git log --oneline --decorate -5

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el culpable NO es HEAD (hay más de un commit)" '[[ "$BAD" != "$ORIG" ]]'
check "el culpable es el commit 'perf:'"             'git log --format=%s -1 "$BAD" | grep -q "^perf:"'
check "no quedó una sesión de bisect activa"         '[[ ! -s "$(git rev-parse --git-path bi/BISECT_LOG)" ]]'
check "calc.py usa return a * b"                      'grep -q "return a \* b" calc.py'
check "los tests pasan"                               './run_tests.sh >/dev/null'
check "existe el tag anotado v1.1.0"                  'git rev-parse --verify v1.1.0 >/dev/null'
check "el tag apunta a HEAD"                           '[[ "$(git rev-parse v1.1.0^{commit})" == "$(git rev-parse HEAD)" ]]'
check "working tree limpio"                            '[[ -z "$(git status --porcelain)" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
