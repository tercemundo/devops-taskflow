#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 04: precedencia de vars, register, set_fact, assert
# Módulo: 05_ansible
# Uso: bash soluciones/05_ansible/04_lab_variables_precedencia_y_registradas.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/05_ansible/04_lab_variables_precedencia_y_registradas.sh"
WORK_DIR="/tmp/lab-ansible-vars"

if [[ -x /tmp/opencode/venv-ansible/bin/ansible-playbook ]]; then
  AP=/tmp/opencode/venv-ansible/bin/ansible-playbook
else
  AP=ansible-playbook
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

step "Paso 1 — corrida normal: ganan las vars del PLAY"
OUT1=$("$AP" -i inventory.yml site.yml 2>&1)
echo "$OUT1" | grep -E 'APP_ENV=|hostname=|resumen|validado' | sed 's/^/  /'

step "Paso 2 — extra vars (-e): el nivel MÁS ALTO de precedencia"
OUT2=$("$AP" -i inventory.yml site.yml -e APP_ENV=extra 2>&1)
echo "$OUT2" | grep -E 'APP_ENV=|validado' | sed 's/^/  /'

step "Paso 3 — assert: un valor inválido frena el play (exit != 0)"
RC3=0
OUT3=$("$AP" -i inventory.yml site.yml -e APP_ENV=no-existe 2>&1) || RC3=$?
echo "  exit=$RC3"
echo "$OUT3" | grep -E 'no es un entorno|failed' | head -2 | sed 's/^/  /'

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "sin -e gana el play (APP_ENV=play)"       'echo "$OUT1" | grep -q "APP_ENV=play "'
check "con -e gana extra vars (APP_ENV=extra)"   'echo "$OUT2" | grep -q "APP_ENV=extra "'
check "register capturó hostname con rc=0"       'echo "$OUT1" | grep -q "rc=0"'
check "set_fact armó el resumen con cpus"        'echo "$OUT1" | grep -q "cpus="'
check "el assert aprobó un entorno válido"       'echo "$OUT1" | grep -q "validado correctamente"'
check "el assert RECHAZÓ el entorno inválido"    '[[ "$RC3" -ne 0 ]]'
check "el fail_msg explica el motivo"            'echo "$OUT3" | grep -q "no-existe no es un entorno válido"'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
