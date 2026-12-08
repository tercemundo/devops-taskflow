#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 06: serial/rolling, any_errors_fatal y estrategias
# Módulo: 05_ansible
# Uso: bash soluciones/05_ansible/06_lab_serial_rolling_y_estrategias.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/05_ansible/06_lab_serial_rolling_y_estrategias.sh"
WORK_DIR="/tmp/lab-ansible-serial"

if [[ -x /tmp/opencode/venv-ansible/bin/ansible-playbook ]]; then
  AP=/tmp/opencode/venv-ansible/bin/ansible-playbook
else
  AP=ansible-playbook
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v "$AP" >/dev/null 2>&1 || die "no hay ansible-playbook"

if [[ ! -f "$WORK_DIR/rolling.yml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"
# idempotencia: limpiar marcas de corridas anteriores
rm -f actualizado-*.txt falla-*.txt

step "Paso 1 — rolling con serial: 1 (tandas de a un host)"
OUT1=$("$AP" -i inventory.yml rolling.yml 2>&1)
echo "$OUT1" | grep -E '^PLAY |migración' | sed 's/^/  /'
MARCAS=$(ls actualizado-*.txt 2>/dev/null | wc -l)
RUNONCE_COUNT=$(echo "$OUT1" | grep -c 'migración ejecutada' || true)
echo "  hosts actualizados: $MARCAS  |  run_once ejecutado: $RUNONCE_COUNT veces (una por tanda)"

step "Paso 2 — falla en local2: any_errors_fatal frena ANTES de local3"
RC2=0
OUT2=$("$AP" -i inventory.yml falla-controlada.yml 2>&1) || RC2=$?
echo "  exit=$RC2"
echo "$OUT2" | grep -E 'fatal|aborting|FATAL' | head -3 | sed 's/^/  /'
for h in local1 local2 local3; do
  if [[ -f "falla-$h.txt" ]]; then echo "  $h: actualizado"; else echo "  $h: NUNCA se tocó"; fi
done

step "Paso 3 — estrategia free (sin lockstep)"
OUT3=$("$AP" -i inventory.yml estrategia-free.yml 2>&1)
echo "$OUT3" | grep 'ejecuta sin esperar' | sed 's/^/  /'

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "rolling actualizó los 3 hosts"           '[[ "$MARCAS" == "3" ]]'
check "run_once corrió una vez por tanda (3)"   '[[ "$RUNONCE_COUNT" == "3" ]]'
check "el playbook con falla devolvió error"    '[[ "$RC2" -ne 0 ]]'
check "local1 quedó actualizado"                '[[ -f falla-local1.txt ]]'
check "local2 alcanzó a marcarse antes de fallar" '[[ -f falla-local2.txt ]]'
check "local3 NUNCA se tocó (any_errors_fatal)" '[[ ! -f falla-local3.txt ]]'
check "strategy free ejecutó los 3 hosts"       'echo "$OUT3" | grep -c "ejecuta sin esperar" | grep -q "^3$"'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
