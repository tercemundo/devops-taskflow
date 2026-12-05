#!/usr/bin/env bash
# ============================================================================
# LAB 01 — Ansible: inventario, comandos ad-hoc, playbook e idempotencia
# Genera archivos exclusivamente en /tmp/lab-infra-ansible.
# Instala, sólo si falta, ansible-core y ansible-lint en un venv compartido.
# No usa sudo, no abre red, no toca el cluster ni el stack de Gitea.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-ansible"
EXPECTED_WORK_DIR="/tmp/lab-infra-ansible"
OWNER="01_lab_ansible_adhoc_inventario_y_playbook"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
ANSIBLE_VENV="$TOOLS_DIR/venvs/ansible"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

step() { printf '\n==> %s\n' "$*"; }

# --- Cadena de herramientas (sólo si falta) ---------------------------------
step "Verificar toolchain de Ansible (venv compartido, se crea sólo si falta)"
if [[ ! -x "$ANSIBLE_VENV/bin/ansible-playbook" ]]; then
  command -v python3 >/dev/null 2>&1 || { echo "ERROR: falta python3" >&2; exit 1; }
  python3 -m venv "$ANSIBLE_VENV"
  "$ANSIBLE_VENV/bin/pip" install --quiet --upgrade pip
  "$ANSIBLE_VENV/bin/pip" install --quiet ansible-core ansible-lint
fi
[[ -x "$ANSIBLE_VENV/bin/ansible-playbook" ]] || {
  echo "ERROR: no se pudo preparar $ANSIBLE_VENV/bin/ansible-playbook" >&2
  exit 1
}
printf '  ansible-playbook: %s\n' "$("$ANSIBLE_VENV/bin/ansible-playbook" --version 2>/dev/null | head -1)"
printf '  ansible-lint:     %s\n' "$("$ANSIBLE_VENV/bin/ansible-lint" --version 2>/dev/null | head -1 | sed 's/\x1b\[[0-9;]*m//g')"

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 077
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{group_vars,playbooks/files,state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > ansible.cfg
[defaults]
# Inventario por defecto para todos los comandos de este directorio.
inventory = ./inventory.yml
# No pide confirmación de intérprete ni de claves: el lab corre en local.
interpreter_python = auto_silent
host_key_checking = False
retry_files_enabled = False
deprecation_warnings = False
force_color = False
stdout_callback = default

[privilege_escalation]
# Este lab nunca escala privilegios: todo ocurre bajo /tmp con el usuario actual.
become = False
EOF

cat <<'EOF' > inventory.yml
---
# Inventario estático de un solo host, sin SSH ni credenciales.
# Ansible carga group_vars/all.yml automáticamente desde este mismo directorio.
all:
  children:
    lab:
      hosts:
        infra-local-01:
          ansible_connection: local
EOF

cat <<'EOF' > group_vars/all.yml
---
# Variables no sensibles del lab. Ninguna de estas líneas es un secreto.
app_name: taskflow
app_port: 8080
app_dir: /tmp/lab-infra-ansible/app
app_banner: "lab 07/01 — inventario, ad-hoc y playbook"
EOF

cat <<'EOF' > playbooks/site.yml
---
- name: Preparar la aplicación local de TaskFlow
  hosts: all
  gather_facts: true

  tasks:
    - name: Verificar las precondiciones antes de tocar nada
      ansible.builtin.assert:
        that:
          - app_dir is match('^/tmp/')
          - app_port | int > 0 and app_port | int < 65536
          - ansible_distribution is defined
          - (ansible_distribution | length) > 0
        success_msg: "entorno válido: {{ ansible_distribution }} {{ ansible_distribution_version }}"
        fail_msg: "precondiciones no cumplidas; el playbook no aplica cambios"

    - name: Crear el directorio de despliegue
      ansible.builtin.file:
        path: "{{ app_dir }}"
        state: directory
        mode: "0755"

    - name: Publicar el banner de versión
      ansible.builtin.copy:
        src: files/banner.txt
        dest: "{{ app_dir }}/banner.txt"
        mode: "0644"

    - name: Confirmar que el host responde con el módulo ping
      ansible.builtin.ping:
        data: pong desde {{ inventory_hostname }}
EOF

cat <<'EOF' > playbooks/files/banner.txt
TaskFlow — lab 07/01
Contenido estático publicado con ansible.builtin.copy.
EOF

cat <<'EOF' > .ansible-lint
---
# Se usa el perfil por defecto de ansible-lint; el lab lo pasa sin excepciones.
exclude_paths:
  - state/
EOF

cat <<'EOF' > state/.gitkeep
EOF

cat <<'EOF' > .gitignore
state/
app/
EOF

cat <<EOF
================================================================
ESCENARIO ANSIBLE LISTO EN: $WORK_DIR
CONSIGNA (inventario, ad-hoc, playbook e idempotencia, sin sudo ni red):
1. Mirá los archivos clave: inventory.yml (host local), group_vars/all.yml
   (variables no sensibles) y playbooks/site.yml (assert, file, copy, ping).
2. Comandos ad-hoc desde $WORK_DIR (el patrón "all" es obligatorio):
   $ANSIBLE_VENV/bin/ansible all -m ansible.builtin.ping
   $ANSIBLE_VENV/bin/ansible all -m ansible.builtin.setup -a 'filter=ansible_*distribution*'
3. Primera ejecución real del playbook (debe informar changed >= 1):
   $ANSIBLE_VENV/bin/ansible-playbook playbooks/site.yml
4. Segunda ejecución: idempotencia obligatoria, changed=0 failed=0.
5. Validación estática completa:
   bash soluciones/07_infraascode/01_lab_ansible_adhoc_inventario_y_playbook.answers.sh
6. Escalada de privilegios y red: prohibidas en este lab. become=False en
   ansible.cfg y ningún task usa apt, service, shell ni fetch por red.
7. El venv $ANSIBLE_VENV es herramienta compartida: los cleanups no lo borran.
NO se usó sudo, no hubo red, no se tocó el cluster k3d ni el stack de Gitea.
================================================================
EOF
