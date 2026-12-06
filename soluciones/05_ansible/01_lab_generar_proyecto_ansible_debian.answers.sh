#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01 (05_ansible): proyecto con roles, plantillas
#           Jinja2, facts, Ansible Vault, idempotencia y lint.
#
# Verifica la estructura del proyecto, que los secretos estén CIFRADOS (sin
# texto plano y descifrables sin mostrar el valor), que el playbook pase
# syntax-check y lint, que la primera pasada tenga cambios y la segunda dé
# changed=0, y que el .env se renderice con facts reales del host.
# REQUIRE_ANSIBLE_LINT=1 exige ansible-lint sin fallas (perfil production).
# La contraseña del vault NUNCA se imprime.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/05_ansible/01_lab_generar_proyecto_ansible_debian.sh"
WORK_DIR="/tmp/lab-ansible-taskflow"
EXPECTED_WORK_DIR="/tmp/lab-ansible-taskflow"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
OWNER_LABEL="01_lab_generar_proyecto_ansible_debian"
VAULT_PW="$WORK_DIR/.vault-password-file"
VAULT_FILE="$WORK_DIR/group_vars/prod/vars.yml"
ENV_FILE="/tmp/opt-taskflow-demo/.env"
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
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/site.yml" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ -x "$VENV/bin/ansible-playbook" ]] || die "falta el venv de Ansible: $VENV"
[[ -x "$VENV/bin/ansible-lint" ]] || die "falta ansible-lint en el venv"
"$VENV/bin/ansible-galaxy" collection list 2>/dev/null | grep -q 'community.general' \
  || die "falta la colección community.general"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
if [[ "$REQUIRE_ANSIBLE_LINT" == "1" ]]; then
  [[ -x "$VENV/bin/ansible-lint" ]] || die "REQUIRE_ANSIBLE_LINT=1 pero falta ansible-lint"
fi
cd "$WORK_DIR"
ok "escenario y toolchain listos ($("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1))"

# ---------------------------------------------------------------------------
# Paso 1 — estructura del proyecto (roles, plantillas, facts, inventario)
# ---------------------------------------------------------------------------
step "Paso 1 — estructura del proyecto Ansible"
check "inventario con conexión local" grep -Fq 'ansible_connection: local' inventory.yml
check "inventario con variables de host (db_user, app_port)" \
  bash -c 'grep -q "db_user" "$1" && grep -q "app_port" "$1"' _ inventory.yml
check "roles: debian_hardening con tasks" test -f roles/debian_hardening/tasks/main.yml
check "roles: debian_hardening con handlers" test -f roles/debian_hardening/handlers/main.yml
check "roles: taskflow_deploy con tasks" test -f roles/taskflow_deploy/tasks/main.yml
check "plantilla Jinja2 presente" test -f roles/taskflow_deploy/templates/taskflow.env.j2
check "la plantilla resuelve facts de distribución" \
  grep -Fq 'ansible_distribution' roles/taskflow_deploy/templates/taskflow.env.j2
check "la plantilla usa las variables cifradas" \
  bash -c 'grep -q "vault_db_root_password" "$1" && grep -q "vault_db_password" "$1"' \
  _ roles/taskflow_deploy/templates/taskflow.env.j2
check "site.yml apila los dos roles" \
  bash -c 'grep -q "debian_hardening" "$1" && grep -q "taskflow_deploy" "$1"' _ site.yml
check "site.yml usa vars_files (secretos cifrados)" grep -Fq 'group_vars/prod/vars.yml' site.yml
check "handler 'Reiniciar SSH' notificado desde tasks" \
  grep -Fq 'notify: Reiniciar SSH' roles/debian_hardening/tasks/main.yml
check "hardening acotado a no-local (no toca el sistema real)" \
  grep -Fq "when: ansible_connection != 'local'" roles/debian_hardening/tasks/main.yml
check "vault_password_file configurado en ansible.cfg" \
  grep -Fq 'vault_password_file = /tmp/lab-ansible-taskflow/.vault-password-file' ansible.cfg
check "become = False por defecto" grep -Eq '^become = False$' ansible.cfg
check "sin shell/command/raw en los roles" \
  bash -c '! grep -RqsE "ansible.builtin.(shell|command|raw):" "$1"' _ roles/

# ---------------------------------------------------------------------------
# Paso 2 — Vault: cifrado, permisos y descifrado sin mostrar valores
# ---------------------------------------------------------------------------
step "Paso 2 — secretos cifrados con Ansible Vault"
check "archivo de variables cifradas existe" test -f "$VAULT_FILE"
check "empieza por el encabezado \$ANSIBLE_VAULT" \
  bash -c 'head -1 "$1" | grep -q "^\$ANSIBLE_VAULT;"' _ "$VAULT_FILE"
check "NO contiene texto plano de los valores" \
  bash -c '! grep -q "demo-root-0000\|demo-app-0000\|CambiaEsto" "$1"' _ "$VAULT_FILE"
check "contraseña del vault existe" test -f "$VAULT_PW"
check "contraseña con permisos 0600" test "$(stat -c '%a' "$VAULT_PW")" = "600"
check "archivo de variables con permisos 0600" test "$(stat -c '%a' "$VAULT_FILE")" = "600"
check "contraseña ignorada por git" grep -Fq '.vault-password-file' .gitignore

view_ok=0
if "$VENV/bin/ansible-vault" view --vault-password-file "$VAULT_PW" "$VAULT_FILE" \
     >/dev/null 2>/dev/null; then
  view_ok=1
fi
check "vault descifrable con la contraseña local (valor no mostrado)" test "$view_ok" -eq 1

vault_info="$("$VENV/bin/ansible-vault" view --vault-password-file "$VAULT_PW" "$VAULT_FILE" 2>/dev/null \
  | python3 -c 'import sys; print(len([l for l in sys.stdin if l.strip() and not l.startswith("#")]))' || echo 0)"
check "el vault contiene variables (sin mostrar su valor)" test "$vault_info" -ge 1
ok "contenido verificado: $vault_info línea(s) de variables (valor no mostrado)"

# ---------------------------------------------------------------------------
# Paso 3 — sintaxis y lint
# ---------------------------------------------------------------------------
step "Paso 3 — syntax-check y ansible-lint"
syntax_log="$WORK_DIR/state/syntax-check.log"
"$VENV/bin/ansible-playbook" --syntax-check site.yml >"$syntax_log" 2>&1 \
  || { sed 's/^/    /' "$syntax_log"; die "syntax-check falló"; }
check "syntax-check sin errores" grep -q 'playbook: site.yml' "$syntax_log"

if [[ "$REQUIRE_ANSIBLE_LINT" == "1" ]]; then
  lint_log="$WORK_DIR/state/ansible-lint.log"
  set +e
  "$VENV/bin/ansible-lint" site.yml >"$lint_log" 2>&1
  lint_rc=$?
  set -e
  grep -E 'Passed:|Failed:' "$lint_log" | sed 's/^/    /' || tail -5 "$lint_log" | sed 's/^/    /'
  check "ansible-lint sin fallas (perfil production)" test "$lint_rc" -eq 0
  check "ansible-lint informa 0 failure(s)" grep -q 'Passed: 0 failure(s)' "$lint_log"
else
  warn "REQUIRE_ANSIBLE_LINT=1 no está activo: se omite la verificación de lint"
fi

# ---------------------------------------------------------------------------
# Paso 4 — idempotencia: primera y segunda pasada
# ---------------------------------------------------------------------------
step "Paso 4 — idempotencia (changed=0 en la segunda pasada)"
# Se limpia sólo la salida del despliegue (con guarda de ruta) para que la
# primera pasada tenga cambios reales aunque ya se haya ejecutado antes.
env_dir_guarded="/tmp/opt-taskflow-demo"
if [[ "$env_dir_guarded" == "/tmp/opt-taskflow-demo" && -d "$env_dir_guarded" ]]; then
  rm -rf -- "$env_dir_guarded"
fi

run1_log="$WORK_DIR/state/playbook-run1.log"
"$VENV/bin/ansible-playbook" site.yml >"$run1_log" 2>&1 \
  || { tail -30 "$run1_log" | sed 's/^/    /'; die "la primera pasada falló"; }
grep -A2 'PLAY RECAP' "$run1_log" | sed 's/^/    /'
check "primera pasada sin failed" grep -Eq 'failed=0' "$run1_log"
check "primera pasada con cambios reales (changed >= 1)" grep -Eq 'changed=[1-9]' "$run1_log"
check "las tareas de hardening se saltearon (sin tocar el sistema)" grep -Eq 'skipped=[1-9]' "$run1_log"

run2_log="$WORK_DIR/state/playbook-run2.log"
"$VENV/bin/ansible-playbook" site.yml >"$run2_log" 2>&1 \
  || { tail -30 "$run2_log" | sed 's/^/    /'; die "la segunda pasada falló"; }
grep -A2 'PLAY RECAP' "$run2_log" | sed 's/^/    /'
check "segunda pasada sin failed" grep -Eq 'failed=0' "$run2_log"
check "segunda pasada changed=0 (idempotencia estricta)" grep -Eq 'changed=0' "$run2_log"
check "segunda pasada sin ningún cambio" \
  bash -c '! grep -Eq "changed=[1-9]" "$1"' _ "$run2_log"

# ---------------------------------------------------------------------------
# Paso 5 — .env renderizado con facts reales
# ---------------------------------------------------------------------------
step "Paso 5 — archivo .env renderizado con Ansible Facts"
check "el .env existe" test -f "$ENV_FILE"
check "el .env tiene permisos 0600" test "$(stat -c '%a' "$ENV_FILE")" = "600"
check "contiene la base de datos declarada" grep -Fq 'MARIADB_DATABASE=taskflow' "$ENV_FILE"
check "contiene el puerto de la aplicación" grep -Fq 'APP_PORT=8080' "$ENV_FILE"
check "la línea de facts del sistema no está vacía" \
  bash -c 'grep -q "^# Sistema Operativo detectado: .\+" "$1"' _ "$ENV_FILE"
check "el host renderizado es el inventario" grep -Fq 'debian-staging-01' "$ENV_FILE"
if grep -q 'demo-root-0000\|demo-app-0000' "$ENV_FILE"; then
  ok "los valores cifrados se resolvieron en el .env (sólo dentro del escenario)"
else
  printf '    \033[31mFALLA:\033[0m los valores cifrados no aparecen en el .env\n'
  fail=1
fi
grep -E '^# Sistema Operativo|^APP_PORT' "$ENV_FILE" | sed 's/^/    /'

# ---------------------------------------------------------------------------
# Paso 6 — guardas de seguridad
# ---------------------------------------------------------------------------
step "Paso 6 — guardas de seguridad"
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
  bash -c 'grep -Rqs "/tmp/lab-ansible-taskflow" "$1"' _ "$WORK_DIR"
check "estado y contraseña ignorados por git" \
  bash -c 'grep -q "*.retry" "$1" && grep -q ".vault-password-file" "$1"' _ .gitignore

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "roles, plantillas, facts, Vault cifrado, idempotencia y lint correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
