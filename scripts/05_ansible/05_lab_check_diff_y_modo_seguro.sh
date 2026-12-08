#!/usr/bin/env bash
# ============================================================================
# LAB 05 — Ansible: --check, --diff, --syntax-check y lint (cambios seguros)
# Módulo: 05_ansible
# Escenario 100% local: sólo archivos dentro de /tmp/lab-ansible-check.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-check"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > inventory.yml
all:
  hosts:
    localhost:
      ansible_connection: local
EOF

cat << 'EOF' > site.yml
---
- name: Configuración declarativa de una app
  hosts: localhost
  gather_facts: false
  vars:
    work_dir: /tmp/lab-ansible-check
  tasks:
    - name: App.conf con el contenido deseado
      ansible.builtin.copy:
        content: |
          APP_ENV=production
          LOG_LEVEL=info
          MAX_WORKERS=4
        dest: "{{ work_dir }}/app.conf"
        mode: "0644"

    - name: Directorio de datos presente
      ansible.builtin.file:
        path: "{{ work_dir }}/datos"
        state: directory
        mode: "0755"
EOF

cat << 'EOF' > .ansible-lint
---
# Config de ansible-lint del proyecto: reglas que decidimos omitir y por qué
skip_list:
  - yaml[line-length]     # permitimos líneas largas en comentarios doc
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (--check, --diff, --syntax-check y ansible-lint):"
echo "0. Toolchain: venv en /tmp/opencode/venv-ansible (o ansible del sistema)"
echo "1. Validación ESTÁTICA antes de ejecutar nada:"
echo "   ansible-playbook --syntax-check site.yml"
echo "   ansible-lint site.yml"
echo "2. Aplicá por primera vez (crea app.conf y datos/):"
echo "   ansible-playbook -i inventory.yml site.yml"
echo "3. Modo CHECK: simula sin tocar NADA:"
echo "   ansible-playbook -i inventory.yml site.yml --check"
echo "   # tras la corrida real no hay cambios pendientes: changed=0"
echo "4. DIFF: rompé el archivo a mano y mirá QUÉ cambiaría sin aplicarlo:"
echo "   sed -i 's/MAX_WORKERS=4/MAX_WORKERS=99/' app.conf"
echo "   ansible-playbook -i inventory.yml site.yml --check --diff"
echo "   # muestra -MAX_WORKERS=99 / +MAX_WORKERS=4 y NO lo modifica"
echo "   grep MAX_WORKERS app.conf     # sigue 99: check no aplica"
echo "5. Aplicá en serio y verificá que vuelve al estado deseado:"
echo "   ansible-playbook -i inventory.yml site.yml"
echo "   grep MAX_WORKERS app.conf     # vuelve a 4"
echo "6. Flujo recomendado para producción:"
echo "   syntax-check -> lint -> --check --diff -> apply -> 2da pasada changed=0"
echo "   (idempotencia: la segunda corrida no debe cambiar nada)"
echo "================================================================="
