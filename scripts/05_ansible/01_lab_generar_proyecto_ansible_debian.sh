#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-taskflow"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"/{group_vars/prod,roles/debian_hardening/{tasks,handlers},roles/taskflow_deploy/{tasks,templates}}
cd "$WORK_DIR"

# Inventario local + preparado para nodos Debian
cat << 'EOF' > inventory.yml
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

# Variables cifrables con Ansible Vault
cat << 'EOF' > group_vars/prod/vars.yml
vault_db_root_password: "CambiaEstoConAnsibleVault2026!"
vault_db_password: "TaskFlowSecretPassword2026!"
EOF

# Role 1: debian_hardening (idempotente)
cat << 'EOF' > roles/debian_hardening/tasks/main.yml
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

cat << 'EOF' > roles/debian_hardening/handlers/main.yml
---
- name: Reiniciar SSH
  ansible.builtin.service:
    name: ssh
    state: reloaded
EOF

# Role 2: taskflow_deploy con plantilla Jinja2
cat << 'EOF' > roles/taskflow_deploy/templates/taskflow.env.j2
# Generado automaticamente por Ansible para {{ inventory_hostname }}
# Sistema Operativo detectado: {{ ansible_distribution }} {{ ansible_distribution_version }}
MARIADB_ROOT_PASSWORD={{ vault_db_root_password }}
MARIADB_DATABASE=taskflow
MARIADB_USER={{ db_user }}
MARIADB_PASSWORD={{ vault_db_password }}
DB_HOST={{ db_host }}
APP_PORT={{ app_port }}
EOF

cat << 'EOF' > roles/taskflow_deploy/tasks/main.yml
---
- name: Crear directorio de despliegue /opt/taskflow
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
cat << 'EOF' > site.yml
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

echo "================================================================="
echo "ESCENARIO ANSIBLE GENERADO EN: $WORK_DIR"
echo "CONSIGNA (Idempotencia, Roles, Jinja2, Ansible Vault y Lint):"
echo "1. Entra en $WORK_DIR y ejecuta validacion estatica:"
echo "   ansible-lint site.yml"
echo "2. Cifra el archivo de secretos con Ansible Vault:"
echo "   ansible-vault encrypt group_vars/prod/vars.yml"
echo "3. Ejecuta primero en modo simulacion (--check --diff):"
echo "   ansible-playbook -i inventory.yml site.yml --check --diff --ask-vault-pass"
echo "4. Aplica el playbook real y verifica el archivo renderizado /tmp/opt-taskflow-demo/.env:"
echo "   ansible-playbook -i inventory.yml site.yml --ask-vault-pass"
echo "5. Vuelve a ejecutar el playbook por segunda vez y comprueba idempotencia (changed=0)."
echo "================================================================="
