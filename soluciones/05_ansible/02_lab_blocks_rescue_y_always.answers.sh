#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02: block/rescue/always, handlers y tags
# Módulo: 05_ansible
# Uso: bash soluciones/05_ansible/02_lab_blocks_rescue_y_always.answers.sh
# Todo corre con ansible_connection=local sobre /tmp/lab-ansible-blocks.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/05_ansible/02_lab_blocks_rescue_y_always.sh"
WORK_DIR="/tmp/lab-ansible-blocks"

# venv aislado si existe; si no, ansible del sistema
if [[ -x /tmp/opencode/venv-ansible/bin/ansible-playbook ]]; then
  AP=/tmp/opencode/venv-ansible/bin/ansible-playbook
else
  AP=ansible-playbook
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v "$AP" >/dev/null 2>&1 || die "no hay ansible-playbook (¿venv /tmp/opencode/venv-ansible?)"

if [[ ! -f "$WORK_DIR/site.yml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — PRIMERA corrida: el block falla y el RESCUE crea el archivo"
OUT1=$("$AP" -i inventory.yml site.yml 2>&1)
echo "$OUT1" | grep -E 'block|RESCUE|rescate|always|ALWAYS|RUNNING HANDLER|PLAY RECAP' -A1 | sed 's/^/  /' | head -20

step "Paso 2 — SEGUNDA corrida: block OK, rescue NO corre, changed=0"
OUT2=$("$AP" -i inventory.yml site.yml 2>&1)
echo "$OUT2" | tail -4 | sed 's/^/  /'

step "Paso 3 — HANDLER: cambio app.conf a mano y el handler se dispara"
echo "OTRO=1" >> app.conf
OUT3=$("$AP" -i inventory.yml site.yml 2>&1)
echo "$OUT3" | grep -E 'RUNNING HANDLER|changed=' | sed 's/^/  /'

step "Paso 4 — TAGS: correr sólo el reporte"
OUT4=$("$AP" -i inventory.yml site.yml --tags reporte 2>&1)
echo "$OUT4" | grep -E 'reporte|Bloque' | sed 's/^/  /'

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "1ra corrida: el rescue se ejecutó"        'echo "$OUT1" | grep -q "el block falló y el rescue creó el archivo"'
check "1ra corrida: creó archivo-requerido.txt"  'grep -q "creado por el rescue" archivo-requerido.txt'
check "1ra corrida: el always se imprimió"       'echo "$OUT1" | grep -q "esto se imprime siempre"'
check "1ra corrida: el handler se disparó"       'echo "$OUT1" | grep -q "RUNNING HANDLER"'
check "2da corrida: el rescue NO se ejecutó"     '! echo "$OUT2" | grep -q "el block falló y el rescue creó el archivo"'
check "2da corrida: idempotente (changed=0)"     'echo "$OUT2" | grep -q "changed=0"'
check "tras editar app.conf, el handler volvió"  'echo "$OUT3" | grep -q "RUNNING HANDLER"'
check "--tags reporte corre SOLO el reporte"     'echo "$OUT4" | grep -q "reporte generado" && ! echo "$OUT4" | grep -q "Bloque principal"'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
