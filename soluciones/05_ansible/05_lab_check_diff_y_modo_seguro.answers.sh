#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 05: --check, --diff, --syntax-check y lint
# Módulo: 05_ansible
# Uso: bash soluciones/05_ansible/05_lab_check_diff_y_modo_seguro.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/05_ansible/05_lab_check_diff_y_modo_seguro.sh"
WORK_DIR="/tmp/lab-ansible-check"

if [[ -x /tmp/opencode/venv-ansible/bin/ansible-playbook ]]; then
  VENV=/tmp/opencode/venv-ansible/bin
  AP=$VENV/ansible-playbook
  AL=$VENV/ansible-lint
else
  AP=ansible-playbook
  AL=ansible-lint
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v "$AP" >/dev/null 2>&1 || die "no hay ansible-playbook"

if [[ ! -f "$WORK_DIR/site.yml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — validación estática: syntax-check y ansible-lint"
"$AP" --syntax-check site.yml && echo "  syntax-check OK"
LINT_RC=0
LINT_OUT=$("$AL" site.yml 2>&1) || LINT_RC=$?
echo "$LINT_OUT" | tail -4 | sed 's/^/  /'
echo "  ansible-lint exit=$LINT_RC"

step "Paso 2 — primera aplicación (crea app.conf y datos/)"
"$AP" -i inventory.yml site.yml >/dev/null
grep MAX_WORKERS app.conf | sed 's/^/  /'

step "Paso 3 — --check tras aplicar: no hay cambios pendientes"
OUT3=$("$AP" -i inventory.yml site.yml --check 2>&1)
echo "$OUT3" | tail -3 | sed 's/^/  /'

step "Paso 4 — --check --diff: muestra el cambio SIN aplicarlo"
sed -i 's/MAX_WORKERS=4/MAX_WORKERS=99/' app.conf
echo "  antes del check: $(grep MAX_WORKERS app.conf)"
OUT4=$("$AP" -i inventory.yml site.yml --check --diff 2>&1)
echo "$OUT4" | grep -E '^[+-]MAX_WORKERS' | sed 's/^/  diff: /'
DESPUES_CHECK=$(grep MAX_WORKERS app.conf)
echo "  después del check: $DESPUES_CHECK  (NO cambió: check no aplica)"

step "Paso 5 — aplicar en serio: vuelve al estado deseado"
"$AP" -i inventory.yml site.yml >/dev/null
FINAL=$(grep MAX_WORKERS app.conf)
echo "  tras apply: $FINAL"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "ansible-lint pasó sin violaciones"       '[[ "$LINT_RC" -eq 0 ]]'
check "--check tras aplicar da changed=0"       'echo "$OUT3" | grep -q "changed=0"'
check "--diff mostró la línea vieja (-99)"      'echo "$OUT4" | grep -q "^-MAX_WORKERS=99"'
check "--diff mostró la línea deseada (+4)"     'echo "$OUT4" | grep -q "^+MAX_WORKERS=4"'
check "--check NO modificó el archivo"          '[[ "$DESPUES_CHECK" == "MAX_WORKERS=99" ]]'
check "el apply restauró el estado deseado"     '[[ "$FINAL" == "MAX_WORKERS=4" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
