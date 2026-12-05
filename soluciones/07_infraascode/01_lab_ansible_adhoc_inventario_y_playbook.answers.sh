#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01: inventario, comandos ad-hoc, playbook e idempotencia
#
# Por defecto: todo se ejecuta en local, sin sudo y sin abrir la red.
# Reutiliza el escenario de /tmp/lab-infra-ansible (lo regenera si falta) y el
# venv compartido /home/devops/devops-taskflow-tools/venvs/ansible.
# REQUIRE_ANSIBLE_LINT=1 exige ansible-lint instalado; por defecto sólo se usa
# si ya está disponible.
# No toca el cluster k3d, el stack de Gitea ni ningún servicio externo.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/07_infraascode/01_lab_ansible_adhoc_inventario_y_playbook.sh"
WORK_DIR="/tmp/lab-infra-ansible"
EXPECTED_WORK_DIR="/tmp/lab-infra-ansible"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
OWNER="01_lab_ansible_adhoc_inventario_y_playbook"
REQUIRE_ANSIBLE_LINT="${REQUIRE_ANSIBLE_LINT:-0}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$REQUIRE_ANSIBLE_LINT" =~ ^[01]$ ]] || die "REQUIRE_ANSIBLE_LINT sólo admite 0 o 1"
[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"
[[ ! -L "$WORK_DIR" || ! -e "$WORK_DIR" ]] || die "$WORK_DIR no puede ser un enlace simbólico"

fail=0
check() {
  local description="$1"
  shift
  if "$@"; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s\n' "$description"
    fail=1
  fi
}

# ---------------------------------------------------------------------------
# Paso 0 — escenario y toolchain (ambos se preparan con el propio generador)
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario y toolchain de Ansible"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/playbooks/site.yml" \
   || ! -x "$VENV/bin/ansible-playbook" ]]; then
  warn "escenario o toolchain ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ -x "$VENV/bin/ansible-playbook" ]] || die "falta $VENV/bin/ansible-playbook"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "la marca de propiedad de $WORK_DIR no coincide con $OWNER"

export PATH="$VENV/bin:$PATH"
# Silencia el aviso de deprecación de DSA de cryptography (ajeno al lab).
export PYTHONWARNINGS="${PYTHONWARNINGS:-ignore}"
export ANSIBLE_FORCE_COLOR=0 ANSIBLE_NOCOLOR=1
cd "$WORK_DIR"
mkdir -p state
chmod 700 state

INVENTORY="$WORK_DIR/inventory.yml"
PLAYBOOK="$WORK_DIR/playbooks/site.yml"
CFG="$WORK_DIR/ansible.cfg"
GROUP_VARS="$WORK_DIR/group_vars/all.yml"
APP_DIR="$(grep -E '^app_dir:' "$GROUP_VARS" | sed 's/^app_dir:[[:space:]]*//')"
APP_DIR="${APP_DIR%\"}"; APP_DIR="${APP_DIR#\"}"

step "Paso 1 — estructura del inventario, variables y configuración"
check "marca de propiedad del lab" test -f "$WORK_DIR/.taskflow-lab-owner"
check "inventario estático presente" test -f "$INVENTORY"
check "conexión local, sin SSH" grep -Fq 'ansible_connection: local' "$INVENTORY"
check "host nombrado infra-local-01" grep -Fq 'infra-local-01' "$INVENTORY"
check "grupo explícito 'lab'" grep -Eq '^[[:space:]]+lab:' "$INVENTORY"
check "group_vars/all.yml presente" test -f "$GROUP_VARS"
check "directorio de aplicación bajo /tmp" grep -Eq "^app_dir:[[:space:]]*/tmp/" "$GROUP_VARS"
check "puerto declarado como entero" grep -Eq '^app_port:[[:space:]]+[0-9]+$' "$GROUP_VARS"
check "become desactivado en ansible.cfg" grep -Eq '^become[[:space:]]*=[[:space:]]*False$' "$CFG"
check "inventario por defecto en ansible.cfg" grep -Eq '^inventory[[:space:]]*=[[:space:]]*\./inventory\.yml$' "$CFG"
check "interpretador automático sin preguntas" grep -Eq '^interpreter_python[[:space:]]*=[[:space:]]*auto_silent$' "$CFG"
check "playbook principal presente" test -f "$PLAYBOOK"
check "playbook usa hosts: all" grep -Eq '^[[:space:]]*hosts:[[:space:]]*all$' "$PLAYBOOK"
check "playbook recoge hechos (gather_facts)" grep -Eq '^[[:space:]]*gather_facts:[[:space:]]*true$' "$PLAYBOOK"
check "módulo de precondiciones assert" grep -Fq 'ansible.builtin.assert:' "$PLAYBOOK"
check "módulo de directorio file" grep -Fq 'ansible.builtin.file:' "$PLAYBOOK"
check "módulo de archivo copy" grep -Fq 'ansible.builtin.copy:' "$PLAYBOOK"
check "módulo de conectividad ping" grep -Fq 'ansible.builtin.ping:' "$PLAYBOOK"
check "fuente del banner publicado" test -f "$WORK_DIR/playbooks/files/banner.txt"
check "configuración de lint reproducible" test -f "$WORK_DIR/.ansible-lint"

if grep -Eqi '(password|passwd|secret|token|api[_-]?key)[[:space:]]*:' "$GROUP_VARS"; then
  printf '    \033[31mFALLA:\033[0m group_vars contiene una clave con apariencia de secreto\n'
  fail=1
else
  ok "group_vars sin claves con apariencia de secreto"
fi
if grep -Eq '^[[:space:]]*(ansible\.builtin\.)?(shell|command|raw):' "$PLAYBOOK"; then
  printf '    \033[31mFALLA:\033[0m el playbook usa shell/command/raw\n'
  fail=1
else
  ok "sin shell, command ni raw (nada de comandos arbitrarios)"
fi
if grep -Eq '^[[:space:]]*become:[[:space:]]*true' "$PLAYBOOK"; then
  printf '    \033[31mFALLA:\033[0m el playbook pide escalada de privilegios\n'
  fail=1
else
  ok "sin become: true en el playbook"
fi
if grep -Eq '(ansible\.builtin\.)?(apt|yum|dnf|package|service|systemd|reboot|user|authorized_key|get_url|uri|git):' "$PLAYBOOK"; then
  printf '    \033[31mFALLA:\033[0m el playbook usa módulos de red, paquetes o servicio\n'
  fail=1
else
  ok "sin módulos de red, paquetes, servicios ni usuarios"
fi
[[ "$fail" -eq 0 ]] || die "fallaron los checks estructurales"

step "Paso 2 — validación estática del playbook"
out="$("$VENV/bin/ansible-playbook" "$PLAYBOOK" --syntax-check 2>&1)" \
  || die "ansible-playbook --syntax-check falló: $out"
printf '%s\n' "$out" | sed 's/^/    /'
ok "sintaxis del playbook válida"

step "Paso 3 — ansible-lint (si está disponible)"
if command -v ansible-lint >/dev/null 2>&1; then
  lint_log="$WORK_DIR/state/ansible-lint.log"
  if ansible-lint "$PLAYBOOK" >"$lint_log" 2>&1; then
    grep -E 'Passed:' "$lint_log" | sed 's/\x1b\[[0-9;]*m//g' | sed 's/^/    /'
    check "ansible-lint sin fallas" grep -q '0 failure(s)' "$lint_log"
  else
    sed 's/^/    /' "$lint_log"
    printf '    \033[31mFALLA:\033[0m ansible-lint devolvió error\n'
    fail=1
  fi
elif [[ "$REQUIRE_ANSIBLE_LINT" == "1" ]]; then
  die "REQUIRE_ANSIBLE_LINT=1 y ansible-lint no está instalado"
else
  warn "ansible-lint no está disponible; se omite sin instalarlo (los demás checks siguen en pie)"
fi

step "Paso 4 — comandos ad-hoc sobre el inventario local"
adhoc_ping="$("$VENV/bin/ansible" all -m ansible.builtin.ping 2>&1)" \
  || die "ad-hoc ping falló: $adhoc_ping"
printf '%s\n' "$adhoc_ping" | sed 's/^/    /'
check "ping ad-hoc responde pong" grep -Fq '"ping": "pong"' <<<"$adhoc_ping"
check "ping ad-hoc sin cambios ni fallos" \
  bash -c 'grep -q "SUCCESS" <<<"$1" && grep -q "\"changed\": false" <<<"$1"' _ "$adhoc_ping"

adhoc_setup="$("$VENV/bin/ansible" all -m ansible.builtin.setup -a 'filter=ansible_distribution' 2>&1)" \
  || die "ad-hoc setup falló: $adhoc_setup"
printf '%s\n' "$adhoc_setup" | sed 's/^/    /'
check "setup expone ansible_distribution" grep -Fq '"ansible_distribution"' <<<"$adhoc_setup"

adhoc_dir="$WORK_DIR/adhoc"
[[ "$adhoc_dir" == "$WORK_DIR/"* ]] || die "ruta ad-hoc inesperada: $adhoc_dir"
rm -rf -- "$adhoc_dir"
adhoc_out="$("$VENV/bin/ansible" all -m ansible.builtin.file \
  -a "path=$adhoc_dir state=directory mode=0755" 2>&1)" \
  || die "ad-hoc file falló: $adhoc_out"
printf '%s\n' "$adhoc_out" | sed 's/^/    /'
check "ad-hoc creó el directorio" test -d "$adhoc_dir"
check "ad-hoc informa changed=true" grep -Fq '"changed": true' <<<"$adhoc_out"

step "Paso 5 — primera ejecución real del playbook"
# Se resetea sólo el artefacto de este lab para que la primera pasada sea real,
# así la respuesta es re-ejecutable sin regenerar el escenario completo.
[[ "$APP_DIR" == "$WORK_DIR/"* && "$APP_DIR" != "$WORK_DIR/" && ! -L "$APP_DIR" ]] \
  || die "app_dir inesperado, no se borra nada: $APP_DIR"
rm -rf -- "$APP_DIR"
run1_log="$WORK_DIR/state/playbook-run1.log"
"$VENV/bin/ansible-playbook" "$PLAYBOOK" >"$run1_log" 2>&1 \
  || { sed 's/^/    /' "$run1_log"; die "la primera ejecución del playbook falló"; }
grep -E '^(TASK|PLAY RECAP|infra-local-01)' "$run1_log" | sed 's/^/    /'
recap() {
  python3 - "$1" "$2" <<'PY'
import re
import sys

log = open(sys.argv[1], encoding="utf-8", errors="replace").read()
match = re.search(
    r"^\S+\s*: ok=(\d+)\s+changed=(\d+)\s+unreachable=(\d+)\s+failed=(\d+)",
    log,
    re.M,
)
if not match:
    raise SystemExit("no se encontró el PLAY RECAP")
values = dict(zip(("ok", "changed", "unreachable", "failed"), map(int, match.groups())))
print(values[sys.argv[2]])
PY
}
run1_ok="$(recap "$run1_log" ok)"
run1_changed="$(recap "$run1_log" changed)"
run1_unreachable="$(recap "$run1_log" unreachable)"
run1_failed="$(recap "$run1_log" failed)"
printf '    ok=%s changed=%s unreachable=%s failed=%s\n' \
  "$run1_ok" "$run1_changed" "$run1_unreachable" "$run1_failed"
check "la primera pasada informa ok >= 4" test "$run1_ok" -ge 4
check "la primera pasada informa changed >= 1" test "$run1_changed" -ge 1
check "sin hosts inalcanzables ni tareas fallidas" \
  bash -c '[[ "$1" == "0" && "$2" == "0" ]]' _ "$run1_unreachable" "$run1_failed"

step "Paso 6 — artefactos creados por el playbook"
check "directorio de despliegue creado" test -d "$APP_DIR"
check "permiso 0755 del directorio" \
  bash -c '[[ "$(stat -c %a "$1")" == "755" ]]' _ "$APP_DIR"
check "banner publicado" test -f "$APP_DIR/banner.txt"
check "permiso 0644 del banner" \
  bash -c '[[ "$(stat -c %a "$1/banner.txt")" == "644" ]]' _ "$APP_DIR"
check "el banner coincide con la fuente" \
  bash -c 'diff -q "$1/playbooks/files/banner.txt" "$1/app/banner.txt" >/dev/null' _ "$WORK_DIR"

step "Paso 7 — segunda ejecución: idempotencia obligatoria"
run2_log="$WORK_DIR/state/playbook-run2.log"
"$VENV/bin/ansible-playbook" "$PLAYBOOK" >"$run2_log" 2>&1 \
  || { sed 's/^/    /' "$run2_log"; die "la segunda ejecución del playbook falló"; }
grep -E '^(PLAY RECAP|infra-local-01)' "$run2_log" | sed 's/^/    /'
run2_ok="$(recap "$run2_log" ok)"
run2_changed="$(recap "$run2_log" changed)"
run2_failed="$(recap "$run2_log" failed)"
check "la segunda pasada mantiene las mismas tareas (ok igual)" \
  bash -c '[[ "$1" == "$2" ]]' _ "$run2_ok" "$run1_ok"
check "la segunda pasada informa changed=0" test "$run2_changed" -eq 0
check "la segunda pasada informa failed=0" test "$run2_failed" -eq 0

step "Paso 8 — modo simulación (--check) sin efectos"
check_log="$WORK_DIR/state/playbook-check.log"
"$VENV/bin/ansible-playbook" "$PLAYBOOK" --check >"$check_log" 2>&1 \
  || { sed 's/^/    /' "$check_log"; die "--check falló"; }
grep -E '^infra-local-01' "$check_log" | sed 's/^/    /'
changed_in() {
  python3 - "$1" <<'PY'
import re
import sys

log = open(sys.argv[1], encoding="utf-8", errors="replace").read()
match = re.search(r"changed=(\d+)", log)
print(match.group(1) if match else "ausente")
PY
}
check_changed="$(changed_in "$check_log")"
check "--check no reporta cambios pendientes (changed=0)" test "$check_changed" = "0"

step "Paso 9 — guardas de seguridad del ejercicio"
check "el playbook no invoca sudo" \
  bash -c '! grep -RqsE "^[[:space:]]*sudo[[:space:]]" --exclude-dir=state "$1"' _ "$WORK_DIR"
check "sin módulos que abren red (uri, get_url, git)" \
  bash -c '! grep -RqsE "(ansible\.builtin\.)?(uri|get_url|git):" --exclude-dir=state "$1"' _ "$WORK_DIR"
check "las rutas gestionadas quedan dentro del escenario" \
  bash -c 'grep -Eq "^app_dir:[[:space:]]*$1/" "$2"' _ "$WORK_DIR" "$GROUP_VARS"

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "inventario local, comandos ad-hoc, playbook, lint e idempotencia verificados"
ok "sin sudo, sin red, sin cambios fuera del escenario"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
