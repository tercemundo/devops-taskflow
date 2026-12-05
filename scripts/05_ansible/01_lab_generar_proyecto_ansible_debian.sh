#!/usr/bin/env bash
# ============================================================================
# LAB 01 — Ansible: proyecto con roles, plantillas Jinja2, facts, Vault y lint
# Módulo: 05_ansible
#
# Genera un escenario real de proyecto Ansible en /tmp/lab-ansible-taskflow:
# inventario local, dos roles (debian_hardening y taskflow_deploy), plantilla
# Jinja2 que resuelve Ansible Facts y un archivo de secretos cifrado con
# Ansible Vault (sin texto plano en disco).
#
# Instala el toolchain de Ansible en el venv compartido y la colección
# community.general SOLO si faltan. NO toca el cluster, el stack de Gitea ni
# el sistema (las tareas de hardening se saltean con ansible_connection=local).
# La contraseña del vault se genera localmente con aleatoriedad del sistema y
# NUNCA se imprime en la salida.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-taskflow"
EXPECTED_WORK_DIR="/tmp/lab-ansible-taskflow"
OWNER="01_lab_generar_proyecto_ansible_debian"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
VENV="$TOOLS_DIR/venvs/ansible"
VAULT_PW="$WORK_DIR/.vault-password-file"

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
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- Toolchain: venv de Ansible + community.general, sólo si faltan ---------
step "Verificar toolchain de Ansible (se instala sólo si falta)"
if [[ -x "$VENV/bin/ansible-playbook" ]]; then
  printf '  %s\n' "$("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1)"
else
  command -v python3 >/dev/null 2>&1 || die "falta python3"
  echo "  creando venv compartido en $VENV"
  mkdir -p "$(dirname "$VENV")"
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --upgrade pip
  "$VENV/bin/pip" install --quiet ansible-core ansible-lint
  printf '  %s\n' "$("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1)"
fi
[[ -x "$VENV/bin/ansible-playbook" ]] || die "no se pudo preparar el venv de Ansible"

# community.general: necesaria para community.general.ufw del rol de hardening.
if "$VENV/bin/ansible-galaxy" collection list 2>/dev/null | grep -q 'community.general'; then
  echo "  community.general ya instalada"
else
  echo "  instalando colección community.general (sólo si falta)"
  "$VENV/bin/ansible-galaxy" collection install community.general >/dev/null
fi
"$VENV/bin/ansible-galaxy" collection list 2>/dev/null | grep -q 'community.general' \
  || die "no se pudo instalar community.general"

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{group_vars/prod,roles/debian_hardening/{tasks,handlers},roles/taskflow_deploy/{tasks,templates},state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# Contraseña del vault: aleatoria del sistema, 0600, sólo dentro del escenario.
# No se imprime jamás (ni en este script ni en las respuestas).
if command -v openssl >/dev/null 2>&1; then
  openssl rand -hex 24 > "$VAULT_PW"
else
  head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$VAULT_PW"
fi
chmod 0600 "$VAULT_PW"
[[ "$(stat -c '%a' "$VAULT_PW")" == "600" ]] || die "permisos de la contraseña del vault"

cat <<'EOF' > ansible.cfg
[defaults]
inventory = ./inventory.yml
interpreter_python = auto_silent
host_key_checking = False
retry_files_enabled = False
# Contraseña del vault local a este escenario. Sólo se usa para descifrar;
# nunca se copia a los logs ni a los reportes.
vault_password_file = /tmp/lab-ansible-taskflow/.vault-password-file

[privilege_escalation]
become = False
become_method = sudo
become_ask_pass = False
EOF

# Inventario local + preparado para nodos Debian
cat <<'EOF' > inventory.yml
all:
  children:
    debian_nodes:
      hosts:
        debian-staging-01:
          ansible_connection: local
          db_host: mariadb
          db_user: taskuser
          app_port: 8080
EOF

# Variables cifrables con Ansible Vault. Se escriben en claro una sola vez y se
# cifran en el lugar: no queda texto plano en el escenario. Valores de
# demostración, no secretos reales.
cat <<'EOF' > group_vars/prod/vars.yml
vault_db_root_password: "demo-root-0000"
vault_db_password: "demo-app-0000"
EOF

export PYTHONWARNINGS=ignore
"$VENV/bin/ansible-vault" encrypt \
  --vault-password-file "$VAULT_PW" \
  --encrypt-vault-id default \
  --output group_vars/prod/vars.yml.tmp \
  group_vars/prod/vars.yml
mv -- group_vars/prod/vars.yml.tmp group_vars/prod/vars.yml
chmod 0600 group_vars/prod/vars.yml
head -1 group_vars/prod/vars.yml | grep -q '^\$ANSIBLE_VAULT;' \
  || die "el archivo de variables no quedó cifrado"
rm -f -- group_vars/prod/vars.yml.tmp

# Role 1: debian_hardening (idempotente). Las tareas se saltean con
# ansible_connection local: practicamos hardening sin tocar el sistema real.
cat <<'EOF' > roles/debian_hardening/tasks/main.yml
---
- name: Instalar paquetes esenciales de seguridad en Debian
  ansible.builtin.apt:
    name:
      - ufw
      - fail2ban
      - unattended-upgrades
    state: present
    update_cache: true
  when: ansible_connection != 'local'

- name: Configurar reglas base de firewall UFW (SSH, HTTP, HTTPS)
  community.general.ufw:
    rule: allow
    port: "{{ item }}"
    proto: tcp
  loop:
    - "22"
    - "80"
    - "443"
  when: ansible_connection != 'local'

- name: Asegurar configuracion SSH sin login de root
  ansible.builtin.lineinfile:
    path: /etc/ssh/sshd_config
    regexp: '^#?PermitRootLogin'
    line: 'PermitRootLogin no'
    validate: '/usr/sbin/sshd -t -f %s'
  notify: Reiniciar SSH
  when: ansible_connection != 'local'
EOF

cat <<'EOF' > roles/debian_hardening/handlers/main.yml
---
- name: Reiniciar SSH
  ansible.builtin.service:
    name: ssh
    state: reloaded
EOF

# Role 2: taskflow_deploy con plantilla Jinja2
cat <<'EOF' > roles/taskflow_deploy/templates/taskflow.env.j2
# Generado automaticamente por Ansible para {{ inventory_hostname }}
# Sistema Operativo detectado: {{ ansible_distribution }} {{ ansible_distribution_version }}
MARIADB_ROOT_PASSWORD={{ vault_db_root_password }}
MARIADB_DATABASE=taskflow
MARIADB_USER={{ db_user }}
MARIADB_PASSWORD={{ vault_db_password }}
DB_HOST={{ db_host }}
APP_PORT={{ app_port }}
EOF

cat <<'EOF' > roles/taskflow_deploy/tasks/main.yml
---
- name: Crear directorio de despliegue
  ansible.builtin.file:
    path: /tmp/opt-taskflow-demo
    state: directory
    mode: "0750"

- name: Renderizar archivo .env desde plantilla Jinja2
  ansible.builtin.template:
    src: taskflow.env.j2
    dest: /tmp/opt-taskflow-demo/.env
    mode: "0600"
EOF

# Playbook principal
cat <<'EOF' > site.yml
---
- name: Aprovisionamiento y Hardening Debian para TaskFlow
  hosts: debian_nodes
  gather_facts: true
  vars_files:
    - group_vars/prod/vars.yml
  roles:
    - debian_hardening
    - taskflow_deploy
EOF

cat <<'EOF' > .gitignore
.vault-password-file
state/*.log
*.retry
EOF

cat <<EOF
=================================================================
ESCENARIO ANSIBLE LISTO EN: $WORK_DIR
CONSIGNA (Roles, Jinja2, facts, Vault, idempotencia y lint):
1. Mirá la estructura y el inventario:
   find $WORK_DIR -type f | sort
   $VENV/bin/ansible-inventory -i inventory.yml --graph
2. Comprobá que los secretos están CIFRADOS (sin texto plano):
   head -1 group_vars/prod/vars.yml      # → \$ANSIBLE_VAULT;1.1;...
   $VENV/bin/ansible-vault view --vault-password-file $VAULT_PW \\
     group_vars/prod/vars.yml > /dev/null && echo 'vault legible'
3. Sintaxis, lint e idempotencia (sin --ask-vault-pass: hay vault_password_file):
   $VENV/bin/ansible-playbook --syntax-check site.yml
   $VENV/bin/ansible-lint site.yml
   $VENV/bin/ansible-playbook site.yml     # 1a pasada: changed >= 1
   $VENV/bin/ansible-playbook site.yml     # 2a pasada: changed=0
4. Verificá el .env renderizado con facts reales:
   cat /tmp/opt-taskflow-demo/.env
5. Validación completa con respuestas:
   REQUIRE_ANSIBLE_LINT=1 bash soluciones/05_ansible/01_lab_generar_proyecto_ansible_debian.answers.sh
6. La contraseña del vault vive en $VAULT_PW (0600, dentro del escenario):
   NO se imprime, NO se copia al repo y el cleanup la borra con el escenario.
Las tareas de hardening se saltean con ansible_connection local: no se toca el
sistema real, el cluster ni el stack de Gitea.
=================================================================
EOF
