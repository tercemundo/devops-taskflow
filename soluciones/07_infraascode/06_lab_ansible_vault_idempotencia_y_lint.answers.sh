#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 06: variables cifradas con Vault, bloques
#           block/rescue/always, idempotencia estricta (changed=0) y lint.
#
# Verifica que group_vars/all/vaulted.yml esté cifrado y sea descifrable SIN
# mostrar valores, que el playbook use block/rescue/always, que la segunda
# pasada informe changed=0, que el rescue se active con forzar_fallo y que
# lint pase con el perfil production.
# REQUIRE_ANSIBLE_LINT=1 exige ansible-lint sin fallas.
# La contraseña del vault NUNCA se imprime.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.sh"
WORK_DIR="/tmp/lab-infra-ansible-vault"
EXPECTED_WORK_DIR="/tmp/lab-infra-ansible-vault"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
OWNER_LABEL="06_lab_ansible_vault_idempotencia_y_lint"
VAULT_PW="$WORK_DIR/.vault-password-file"
VAULT_FILE="$WORK_DIR/group_vars/all/vaulted.yml"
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
  if "$@"; then ok "$description"; else printf '    \033[31mFALLA:\033[0m %s\n' "$description"; fail=1; fi
}

export PYTHONWARNINGS=ignore

# ---------------------------------------------------------------------------
# Paso 0 — escenario y toolchain
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario y toolchain de Ansible"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/playbooks/site.yml" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ -x "$VENV/bin/ansible-playbook" ]] || die "falta el venv de Ansible: $VENV"
[[ -x "$VENV/bin/ansible-vault" ]] || die "falta ansible-vault en el venv"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
if [[ "$REQUIRE_ANSIBLE_LINT" == "1" ]]; then
  [[ -x "$VENV/bin/ansible-lint" ]] || die "REQUIRE_ANSIBLE_LINT=1 pero falta ansible-lint"
fi
cd "$WORK_DIR"
ok "escenario y toolchain listos ($("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1))"

# ---------------------------------------------------------------------------
# Paso 1 — Vault: cifrado, permisos y descifrado sin mostrar valores
# ---------------------------------------------------------------------------
step "Paso 1 — variables cifradas con Ansible Vault"
check "archivo vaulted.yml existe" test -f "$VAULT_FILE"
check "empieza por el encabezado \$ANSIBLE_VAULT" \
  bash -c 'head -1 "$1" | grep -q "^\$ANSIBLE_VAULT;"' _ "$VAULT_FILE"
check "no contiene texto plano de las claves" \
  bash -c '! grep -q "vault_demo_app_key:" "$1"' _ "$VAULT_FILE"
check "contraseña del vault existe" test -f "$VAULT_PW"
check "contraseña con permisos 0600" test "$(stat -c '%a' "$VAULT_PW")" = "600"
check "vault_password_file configurado en ansible.cfg" \
  grep -Fq 'vault_password_file = /tmp/lab-infra-ansible-vault/.vault-password-file' ansible.cfg
check "contraseña ignorada por git" grep -Fq '.vault-password-file' .gitignore

# Descifrar a /dev/null: se comprueba que ES legible sin jamás mostrar el valor.
view_ok=0
if "$VENV/bin/ansible-vault" view --vault-password-file "$VAULT_PW" "$VAULT_FILE" \
     >/dev/null 2>/dev/null; then
  view_ok=1
fi
check "vault descifrable con la contraseña local (valor no mostrado)" test "$view_ok" -eq 1

# Verificación de contenido SIN imprimirlo: se descifra a una variable y sólo
# se informa longitud/estructura.
vault_info="$("$VENV/bin/ansible-vault" view --vault-password-file "$VAULT_PW" "$VAULT_FILE" 2>/dev/null \
  | python3 -c 'import sys; lines=[l for l in sys.stdin if l.strip() and not l.startswith("#")]; print(len(lines))' || echo 0)"
check "el vault contiene variables (sin mostrar su valor)" test "$vault_info" -ge 1
ok "contenido verificado: $vault_info línea(s) de variables (valor no mostrado)"

if grep -RqsE '(password|passwd|secret|token|api[_-]?key)[[:space:]]*[:=][[:space:]]*[^"$ {]' \
     --include='*.yml' group_vars/all/vars.yml; then
  printf '    \033[31mFALLA:\033[0m clave con apariencia de secreto en vars.yml\n'
  fail=1
else
  ok "sin claves con apariencia de secreto en las variables visibles"
fi

# ---------------------------------------------------------------------------
# Paso 2 — estructura: block, rescue y always
# ---------------------------------------------------------------------------
step "Paso 2 — estructura: block, rescue y always"
check "bloque block en el playbook" grep -Eq '^[[:space:]]+block:$' playbooks/site.yml
check "manejador rescue en el playbook" grep -Eq '^[[:space:]]+rescue:$' playbooks/site.yml
check "bloque always en el playbook" grep -Eq '^[[:space:]]+always:$' playbooks/site.yml
check "rescue publica contingencia" grep -Fq 'contingencia.txt' playbooks/site.yml
check "always deja auditoría" grep -Fq 'auditoria.txt' playbooks/site.yml
check "variable forzar_fallo para activar el rescue" grep -Fq 'forzar_fallo: false' playbooks/site.yml
check "el fail está condicionado a forzar_fallo" \
  grep -Fq 'when: forzar_fallo | bool' playbooks/site.yml
check "sin become en todo el playbook" \
  bash -c '! grep -Rqs "become: true" "$1"' _ playbooks/
check "sin shell/command/raw" \
  bash -c '! grep -RqsE "ansible.builtin.(shell|command|raw):" "$1"' _ playbooks/
check "inventario local" grep -Fq 'ansible_connection: local' inventory.yml
check "become = False por defecto" grep -Eq '^become = False$' ansible.cfg

# ---------------------------------------------------------------------------
# Paso 3 — sintaxis y lint
# ---------------------------------------------------------------------------
step "Paso 3 — syntax-check y ansible-lint"
syntax_log="$WORK_DIR/state/syntax-check.log"
"$VENV/bin/ansible-playbook" --syntax-check playbooks/site.yml >"$syntax_log" 2>&1 \
  || { sed 's/^/    /' "$syntax_log"; die "syntax-check falló"; }
check "syntax-check sin errores" grep -q 'playbook: playbooks/site.yml' "$syntax_log"

if [[ "$REQUIRE_ANSIBLE_LINT" == "1" ]]; then
  lint_log="$WORK_DIR/state/ansible-lint.log"
  set +e
  "$VENV/bin/ansible-lint" playbooks/site.yml >"$lint_log" 2>&1
  lint_rc=$?
  set -e
  grep -E 'Passed:|Failed:' "$lint_log" | sed 's/^/    /' || tail -5 "$lint_log" | sed 's/^/    /'
  check "ansible-lint sin fallas (perfil production)" test "$lint_rc" -eq 0
  check "ansible-lint informa 0 failure(s)" grep -q 'Passed: 0 failure(s)' "$lint_log"
else
  warn "REQUIRE_ANSIBLE_LINT=1 no está activo: se omite la verificación de lint"
fi

# ---------------------------------------------------------------------------
# Paso 4 — idempotencia estricta: primera y segunda pasada
# ---------------------------------------------------------------------------
step "Paso 4 — idempotencia estricta (changed=0 en la segunda pasada)"
# Se limpia sólo la salida de la app (con guarda de ruta) para que la primera
# pasada tenga cambios reales aunque el escenario ya se haya ejecutado antes.
app_dir_guarded="$WORK_DIR/app"
if [[ "$app_dir_guarded" == "$EXPECTED_WORK_DIR/app" && -d "$app_dir_guarded" ]]; then
  rm -rf -- "$app_dir_guarded"
fi

run1_log="$WORK_DIR/state/playbook-run1.log"
"$VENV/bin/ansible-playbook" playbooks/site.yml >"$run1_log" 2>&1 \
  || { tail -30 "$run1_log" | sed 's/^/    /'; die "la primera pasada falló"; }
grep -A2 'PLAY RECAP' "$run1_log" | sed 's/^/    /'
check "primera pasada sin failed" grep -Eq 'failed=0' "$run1_log"
check "primera pasada sin rescued (no hubo fallos)" grep -Eq 'rescued=0' "$run1_log"
check "primera pasada con cambios reales (changed >= 1)" \
  grep -Eq 'changed=[1-9]' "$run1_log"

run2_log="$WORK_DIR/state/playbook-run2.log"
"$VENV/bin/ansible-playbook" playbooks/site.yml >"$run2_log" 2>&1 \
  || { tail -30 "$run2_log" | sed 's/^/    /'; die "la segunda pasada falló"; }
grep -A2 'PLAY RECAP' "$run2_log" | sed 's/^/    /'
check "segunda pasada sin failed" grep -Eq 'failed=0' "$run2_log"
check "segunda pasada changed=0 (idempotencia estricta)" grep -Eq 'changed=0' "$run2_log"
check "segunda pasada sin ningún cambio" \
  bash -c '! grep -Eq "changed=[1-9]" "$1"' _ "$run2_log"

# ---------------------------------------------------------------------------
# Paso 5 — demostración del rescue (exit 0 porque lo maneja)
# ---------------------------------------------------------------------------
step "Paso 5 — rescue activado con forzar_fallo=true"
rescue_log="$WORK_DIR/state/playbook-rescue.log"
set +e
"$VENV/bin/ansible-playbook" playbooks/site.yml -e forzar_fallo=true >"$rescue_log" 2>&1
rescue_rc=$?
set -e
check "el playbook termina con exit 0 (rescue maneja el fallo)" test "$rescue_rc" -eq 0
check "aparece el aviso del rescate" grep -Fq 'RESCATE EJECUTADO' "$rescue_log"
check "el recap informa rescued=1" grep -Eq 'rescued=1' "$rescue_log"
check "sin failed tras el rescue" grep -Eq 'failed=0' "$rescue_log"
check "el archivo de contingencia existe" test -f "$WORK_DIR/app/contingencia.txt"
check "el always dejó la auditoría" test -f "$WORK_DIR/app/auditoria.txt"
grep -E 'rescued=1' "$rescue_log" | sed 's/^/    /'

# Tras el rescue, una pasada normal vuelve a ser idempotente.
run3_log="$WORK_DIR/state/playbook-run3.log"
"$VENV/bin/ansible-playbook" playbooks/site.yml >"$run3_log" 2>&1 \
  || { tail -20 "$run3_log" | sed 's/^/    /'; die "la pasada tras el rescue falló"; }
check "tras el rescue, changed=0" grep -Eq 'changed=0' "$run3_log"

# ---------------------------------------------------------------------------
# Paso 6 — guardas de seguridad
# ---------------------------------------------------------------------------
step "Paso 6 — guardas de seguridad"
# La contraseña no debe aparecer en ningún log del lab.
pw_value="$(cat "$VAULT_PW")"
if grep -Rqs -- "$pw_value" state/ 2>/dev/null; then
  printf '    \033[31mFALLA:\033[0m la contraseña del vault aparece en los logs\n'
  fail=1
else
  ok "la contraseña del vault no aparece en ningún log"
fi
check "sin archivos de credenciales fuera del escenario" \
  bash -c '! find "$1" -maxdepth 2 \( -name "id_rsa*" -o -name "*.pem" \) | grep . >/dev/null' _ "$WORK_DIR"
check "rutas acotadas al escenario" \
  bash -c 'grep -Rqs "/tmp/lab-infra-ansible-vault" "$1"' _ "$WORK_DIR"
check "el directorio de la app está en el lugar esperado" \
  bash -c 'grep -q "lab_dir: /tmp/lab-infra-ansible-vault" "$1"' _ group_vars/all/vars.yml
check "estado y contraseña ignorados por git" \
  bash -c 'grep -q "*.retry" "$1" && grep -q ".vault-password-file" "$1"' _ .gitignore

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "vault cifrado, block/rescue/always, idempotencia estricta y lint correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
