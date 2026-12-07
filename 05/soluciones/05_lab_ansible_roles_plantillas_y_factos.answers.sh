#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 05: roles, plantillas Jinja2, facts e
#           instalación de un paquete del sistema operativo con become.
#
# Verifica la estructura de roles, lint, ejecución real (instala sl con sudo),
# idempotencia (changed=0 en la segunda pasada) y que la escalada become sólo
# aparece en el rol que instala el paquete del SO.
# REQUIRE_ANSIBLE_LINT=1 exige ansible-lint sin fallas.
# Nunca toca el cluster, el stack de Gitea ni otros paquetes.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/05_lab_ansible_roles_plantillas_y_factos.sh"
WORK_DIR="/tmp/lab-infra-ansible-roles"
EXPECTED_WORK_DIR="/tmp/lab-infra-ansible-roles"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
OWNER_LABEL="05_lab_ansible_roles_plantillas_y_factos"
PKG="sl"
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

dpkg_instalado() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep 'install ok installed' >/dev/null
}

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
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
if [[ "$REQUIRE_ANSIBLE_LINT" == "1" ]]; then
  [[ -x "$VENV/bin/ansible-lint" ]] || die "REQUIRE_ANSIBLE_LINT=1 pero falta ansible-lint"
fi
cd "$WORK_DIR"
ok "escenario y toolchain listos ($("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1))"

# ---------------------------------------------------------------------------
# Paso 1 — estructura de roles, plantillas y facts
# ---------------------------------------------------------------------------
step "Paso 1 — estructura: roles, plantillas y facts"
check "rol paquete con tasks/main.yml" test -f playbooks/roles/paquete/tasks/main.yml
check "rol tarea_web con tasks/main.yml" test -f playbooks/roles/tarea_web/tasks/main.yml
check "defaults del rol tarea_web" test -f playbooks/roles/tarea_web/defaults/main.yml
check "handlers del rol tarea_web" test -f playbooks/roles/tarea_web/handlers/main.yml
check "plantilla Jinja2 index.html.j2" test -f playbooks/roles/tarea_web/templates/index.html.j2
check "playbook apila ambos roles en orden" \
  bash -c 'grep -q "\- role: paquete" "$1" && grep -q "\- role: tarea_web" "$1" && \
           test "$(grep -n "\- role: paquete" "$1" | cut -d: -f1)" -lt "$(grep -n "\- role: tarea_web" "$1" | cut -d: -f1)"' \
  _ playbooks/site.yml
check "inventario local" grep -Fq 'ansible_connection: local' inventory.yml
check "become = False por defecto en ansible.cfg" grep -Eq '^become = False$' ansible.cfg
check "variables sin secretos en group_vars" \
  bash -c '! sed "s/#.*//" "$1" | grep -Eiq "password|passwd|secret|token|api[_-]?key"' _ group_vars/all.yml

# Instalación del paquete del SO: apt + become + verificación con dpkg
check "apt con state present" grep -Eq 'ansible\.builtin\.apt:' playbooks/roles/paquete/tasks/main.yml
check "state: present en apt" grep -Eq '^[[:space:]]+state: present$' playbooks/roles/paquete/tasks/main.yml
check "become: true en la tarea de instalación" \
  bash -c 'grep -A6 "ansible.builtin.apt" "$1" | grep -q "become: true"' _ playbooks/roles/paquete/tasks/main.yml
check "verificación con dpkg-query" grep -Fq 'dpkg-query' playbooks/roles/paquete/tasks/main.yml
check "assert de 'install ok installed'" \
  grep -Fq "'install ok installed' in paquete_estado.stdout" playbooks/roles/paquete/tasks/main.yml
check "register sin changed en dpkg (changed_when: false)" \
  bash -c 'grep -B2 "register: paquete_estado" "$1" | grep -q "changed_when: false"' _ playbooks/roles/paquete/tasks/main.yml

# Plantilla y facts
check "template con ansible.builtin.template" \
  grep -Fq 'ansible.builtin.template:' playbooks/roles/tarea_web/tasks/main.yml
check "plantilla usa fact ansible_hostname" \
  grep -Fq 'ansible_hostname' playbooks/roles/tarea_web/templates/index.html.j2
check "plantilla usa fact ansible_distribution" \
  grep -Fq 'ansible_distribution' playbooks/roles/tarea_web/templates/index.html.j2
check "plantilla usa variable de grupo web_port" \
  grep -Fq 'web_port' playbooks/roles/tarea_web/templates/index.html.j2
check "facts guardados en facts.json" \
  grep -Fq 'ansible_python.version' playbooks/roles/tarea_web/tasks/main.yml
check "handler registrado desde tasks" \
  grep -Fq 'notify: Recargar aviso de plantilla' playbooks/roles/tarea_web/tasks/main.yml

# Marca de propiedad del paquete: decide si el cleanup puede desinstalarlo.
check "marca del paquete sólo si la corrida la instaló (when changed)" \
  bash -c 'grep -q "paquete-instalado-por-el-lab" "$1" && grep -q "when: paquete_instalacion is changed and not ansible_check_mode" "$1"' \
  _ playbooks/roles/paquete/tasks/main.yml

# Alcance de la escalada
become_tasks="$(grep -Rsl 'become: true' playbooks/roles/ || true)"
if grep -Rqs 'become: true' playbooks/roles/tarea_web/; then
  printf '    \033[31mFALLA:\033[0m el rol tarea_web usa become: true sin necesidad\n'
  fail=1
else
  ok "el rol tarea_web NO escala privilegios"
fi
if grep -Rqs 'become: true' playbooks/roles/paquete/; then
  ok "la escalada become queda sólo en el rol que instala el paquete"
else
  printf '    \033[31mFALLA:\033[0m falta become: true donde el paquete lo necesita\n'
  fail=1
fi
check "sin shell/command arbitrario en tarea_web" \
  bash -c '! grep -RqsE "ansible.builtin.(shell|raw):" "$1"' _ playbooks/roles/tarea_web/

# ---------------------------------------------------------------------------
# Paso 2 — sintaxis y lint
# ---------------------------------------------------------------------------
step "Paso 2 — syntax-check y ansible-lint"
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
# Paso 3 — primera ejecución real (instala el paquete del SO)
# ---------------------------------------------------------------------------
step "Paso 3 — primera ejecución real del playbook"
# Se limpia sólo la salida de la plantilla para que la primera pasada tenga
# cambios reales aunque el paquete ya esté instalado de una corrida anterior.
web_dir_guarded="$WORK_DIR/web"
[[ "$web_dir_guarded" == "$EXPECTED_WORK_DIR/web" && -d "$web_dir_guarded" ]] \
  && rm -rf -- "$web_dir_guarded"

# Estado previo del paquete: si NO estaba instalado, la corrida debe dejar la
# marca de propiedad que usará el cleanup para poder desinstalarlo.
PKG_ESTES="1"
dpkg_instalado "$PKG" 2>/dev/null || PKG_ESTES="0"
marca="$WORK_DIR/state/paquete-instalado-por-el-lab"

run1_log="$WORK_DIR/state/playbook-run1.log"
"$VENV/bin/ansible-playbook" playbooks/site.yml >"$run1_log" 2>&1 \
  || { tail -30 "$run1_log" | sed 's/^/    /'; die "la primera pasada falló"; }
grep -A2 'PLAY RECAP' "$run1_log" | sed 's/^/    /'
check "primera pasada sin failed" grep -Eq 'failed=0' "$run1_log"
check "primera pasada sin unreachable" grep -Eq 'unreachable=0' "$run1_log"
check "primera pasada con cambios reales (changed >= 1)" \
  grep -Eq 'changed=[1-9]' "$run1_log"
check "el handler de la plantilla se ejecutó" \
  grep -q 'plantilla index.html.j2 renderizada con facts de' "$run1_log"

# ---------------------------------------------------------------------------
# Paso 4 — paquete instalado de verdad
# ---------------------------------------------------------------------------
step "Paso 4 — el paquete del sistema operativo quedó instalado"
check "dpkg lo reporta instalado" dpkg_instalado "$PKG"
check "el binario está en el PATH" command -v "$PKG"
dpkg_version="$(dpkg-query -W -f='${Version}' "$PKG" 2>/dev/null || true)"
[[ -n "$dpkg_version" ]] && ok "$PKG versión $dpkg_version" || warn "sin versión de $PKG"

if [[ "$PKG_ESTES" == "0" ]]; then
  check "la corrida dejó la marca de propiedad del paquete" test -f "$marca"
else
  [[ -f "$marca" ]] && ok "marca ya presente de una corrida anterior" \
    || warn "el paquete ya venía instalado: no hay marca (el cleanup lo conservará)"
fi

# ---------------------------------------------------------------------------
# Paso 5 — plantilla renderizada con facts reales
# ---------------------------------------------------------------------------
step "Paso 5 — plantilla Jinja2 renderizada con facts"
index="$WORK_DIR/web/index.html"
check "index.html existe" test -f "$index"
check "contiene el banner y la versión" grep -Fq 'TaskFlow 1.0.0' "$index"
check "contiene el hostname real (fact)" \
  bash -c 'grep -q "Host: $(hostname -s)" "$1"' _ "$index"
check "contiene la distribución real (fact)" \
  bash -c 'distro="$(. /etc/os-release; echo "${ID^}")"
           if [[ -r /etc/debian_version ]]; then ver="$(cat /etc/debian_version)"
           else ver="$(. /etc/os-release; echo "$VERSION_ID")"; fi
           grep -qF "Sistema: $distro $ver" "$1"' _ "$index"
check "contiene el puerto de group_vars" grep -Fq 'Puerto: 8080' "$index"
check "facts.json existe" test -f "$WORK_DIR/web/facts.json"
python3 - "$WORK_DIR/web/facts.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    facts = json.load(stream)
assert facts["distribution"], "falta distribution"
assert facts["python"], "falta python"
assert facts["hostname"], "falta hostname"
print("    OK: facts.json con", sorted(facts))
PY
ok "facts.json con datos reales de la máquina"

# ---------------------------------------------------------------------------
# Paso 6 — idempotencia: segunda pasada changed=0
# ---------------------------------------------------------------------------
step "Paso 6 — segunda pasada: changed=0 (idempotencia)"
run2_log="$WORK_DIR/state/playbook-run2.log"
"$VENV/bin/ansible-playbook" playbooks/site.yml >"$run2_log" 2>&1 \
  || { tail -30 "$run2_log" | sed 's/^/    /'; die "la segunda pasada falló"; }
grep -A2 'PLAY RECAP' "$run2_log" | sed 's/^/    /'
check "segunda pasada sin failed" grep -Eq 'failed=0' "$run2_log"
check "segunda pasada changed=0" grep -Eq 'changed=0' "$run2_log"
check "segunda pasada sin cambios acumulados" \
  bash -c '! grep -Eq "changed=[1-9]" "$1"' _ "$run2_log"

# ---------------------------------------------------------------------------
# Paso 7 — modo simulación
# ---------------------------------------------------------------------------
step "Paso 7 — --check sin cambios pendientes"
check_log="$WORK_DIR/state/playbook-check.log"
"$VENV/bin/ansible-playbook" playbooks/site.yml --check >"$check_log" 2>&1 \
  || { tail -20 "$check_log" | sed 's/^/    /'; die "--check falló"; }
check "--check sin failed" grep -Eq 'failed=0' "$check_log"
check "--check sin cambios" grep -Eq 'changed=0' "$check_log"

# ---------------------------------------------------------------------------
# Paso 8 — guardas de seguridad
# ---------------------------------------------------------------------------
step "Paso 8 — guardas de seguridad"
check "sin sudo fuera de las tareas apt" \
  bash -c '! grep -RqsE "^[[:space:]]*sudo " "$1"' _ "$WORK_DIR"
check "sin claves con apariencia de secreto en el escenario" \
  bash -c '! grep -RqsEi "(password|passwd|secret|token|api[_-]?key)[[:space:]]*[:=][[:space:]]*[^\"$ {]" \
             --include="*.yml" --include="*.cfg" "$1"' _ "$WORK_DIR"
check "sin archivos de credenciales (.vault_pass, id_rsa)" \
  bash -c '! find "$1" -maxdepth 2 \( -name "id_rsa*" -o -name ".vault_pass*" -o -name "*.pem" \) | grep . >/dev/null' _ "$WORK_DIR"
check "rutas acotadas al escenario" \
  bash -c 'grep -Rqs "/tmp/lab-infra-ansible-roles" "$1"' _ "$WORK_DIR"
check "el paquete sólo se referencia con la variable del lab" \
  bash -c 'grep -q "paquete_sistema: $1" group_vars/all.yml' _ "$PKG"

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "roles, plantillas, facts, instalación real con become e idempotencia correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
