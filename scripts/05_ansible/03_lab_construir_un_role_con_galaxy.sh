#!/usr/bin/env bash
# ============================================================================
# LAB 03 — Ansible: construir un ROLE desde cero con ansible-galaxy
# Módulo: 05_ansible
# Escenario 100% local: el role renderiza una página en /tmp, no toca servicios.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-role"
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
- name: Consumir el role tf_web
  hosts: localhost
  gather_facts: false
  roles:
    - role: tf_web
      # vars del PLAY > defaults del role: así se REUSA el mismo role
      # con distintos valores sin tocar su código
      vars:
        tf_web_titulo: "TaskFlow PRODUCCION"
        tf_web_puerto: 8080
EOF

cat << 'EOF' > site-staging.yml
---
- name: El MISMO role, otros valores (reutilización)
  hosts: localhost
  gather_facts: false
  roles:
    - role: tf_web
      vars:
        tf_web_titulo: "TaskFlow STAGING"
        tf_web_puerto: 9090
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Cómo se construye un role y POR QUÉ usamos roles):"
echo "0. Toolchain: venv en /tmp/opencode/venv-ansible (o ansible del sistema)"
echo "1. Creá el esqueleto del role con ansible-galaxy:"
echo "   ansible-galaxy init roles/tf_web"
echo "   find roles -type d | sort"
echo "   # tasks/ handlers/ templates/ files/ vars/ defaults/ meta/ tests/"
echo "2. Completá el role:"
echo "   a) roles/tf_web/tasks/main.yml -> instala/renderiza la página:"
echo "      - template: src=index.html.j2 dest={{ tf_web_destino }}/index.html"
echo "   b) roles/tf_web/templates/index.html.j2 -> usa {{ tf_web_titulo }}"
echo "      y {{ tf_web_puerto }}"
echo "   c) roles/tf_web/defaults/main.yml -> valores por defecto:"
echo "      tf_web_titulo: TaskFlow (default)"
echo "      tf_web_puerto: 80"
echo "      tf_web_destino: /tmp/lab-ansible-role/salida"
echo "   d) roles/tf_web/meta/main.yml -> author, description, license,"
echo "      min_ansible_version y dependencies"
echo "3. Aplicá el playbook que consume el role:"
echo "   ansible-playbook -i inventory.yml site.yml"
echo "   cat salida/index.html     # TaskFlow PRODUCCION :8080"
echo "4. REUTILIZACIÓN (la razón de ser de los roles):"
echo "   ansible-playbook -i inventory.yml site-staging.yml"
echo "   cat salida/index.html     # mismo role, ahora STAGING :9090"
echo "5. defaults vs vars (precedencia, de menor a mayor):"
echo "   defaults del role < vars del role < vars del play < extra vars (-e)"
echo "   Probá: ansible-playbook -i inventory.yml site.yml -e tf_web_puerto=7000"
echo "6. POR QUÉ ROLES y no un playbook gigante:"
echo "   - empaquetan tasks+templates+files+handlers+defaults en UNA unidad"
echo "   - se reutilizan en N playbooks/entornos cambiando sólo variables"
echo "   - se comparten (galaxy, git) y se versionan con dependencies en meta"
echo "   - defaults = API pública del role: documentá ahí cada variable"
echo "================================================================="
