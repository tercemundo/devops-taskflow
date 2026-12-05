#!/usr/bin/env bash
# ============================================================================
# LAB 05 — Ansible: roles, plantillas Jinja2, facts e instalación de un
#           paquete del sistema operativo con become.
# Genera archivos exclusivamente en /tmp/lab-infra-ansible-roles.
# Instala el toolchain de Ansible en el venv compartido sólo si falta.
# Instala el paquete del lab (sl) con become; el cleanup lo desinstala sólo
# si lo instaló este ejercicio.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-ansible-roles"
EXPECTED_WORK_DIR="/tmp/lab-infra-ansible-roles"
OWNER="05_lab_ansible_roles_plantillas_y_factos"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
VENV="$TOOLS_DIR/venvs/ansible"
PKG="sl"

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

# --- Toolchain: venv de Ansible sólo si falta --------------------------------
step "Verificar toolchain de Ansible (se instala sólo si falta)"
if [[ -x "$VENV/bin/ansible-playbook" ]] && [[ -x "$VENV/bin/ansible-lint" ]]; then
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

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 022
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{playbooks/roles/{paquete,tarea_web}/tasks,playbooks/roles/tarea_web/{templates,defaults,handlers},group_vars,state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > ansible.cfg
[defaults]
inventory = ./inventory.yml
roles_path = ./playbooks/roles
interpreter_python = auto_silent
host_key_checking = False
retry_files_enabled = False
stdout_callback = default

[privilege_escalation]
become = False
become_method = sudo
become_ask_pass = False
EOF

cat <<'EOF' > inventory.yml
all:
  children:
    lab:
      hosts:
        infra-local-01:
          ansible_connection: local
EOF

cat <<'EOF' > group_vars/all.yml
# Variables del lab. Sin secretos: las respuestas verifican que no haya
# claves con apariencia de password, token o secret.
lab_dir: /tmp/lab-infra-ansible-roles
web_port: 8080
paquete_sistema: sl
app_version: "1.0.0"
EOF

# --- Rol paquete: instalación real del SO -----------------------------------
cat <<'EOF' > playbooks/roles/paquete/tasks/main.yml
---
# Rol de instalación de un paquete del sistema operativo.
# become: true es NECESARIO aquí: apt necesita privilegios de root. Es la
# única razón de la escalada en este lab y se pide de forma explícita,
# tarea por tarea (ansible.cfg tiene become = False por defecto).
- name: Instalar el paquete del sistema operativo
  ansible.builtin.apt:
    name: "{{ paquete_sistema }}"
    state: present
    update_cache: true
  become: true
  register: paquete_instalacion

- name: Verificar con dpkg que el paquete quedó instalado
  ansible.builtin.command:
    cmd: "dpkg-query -W -f=${Status} {{ paquete_sistema }}"
  become: true
  changed_when: false
  register: paquete_estado
  # En modo --check no se ejecutan comandos: se omite la verificación.
  when: not ansible_check_mode

- name: Confirmar que dpkg lo reporta como instalado
  ansible.builtin.assert:
    that:
      - "'install ok installed' in paquete_estado.stdout"
    success_msg: "{{ paquete_sistema }} instalado correctamente"
    fail_msg: "{{ paquete_sistema }} no figura instalado"
  when: not ansible_check_mode

# Marca de propiedad del paquete: sólo se escribe si ESTA corrida instaló el
# paquete (apt informó changed). El cleanup la usa para decidir si desinstala:
# si el paquete ya venía instalado antes del lab, la marca no existe y el
# cleanup lo conserva.
- name: Registrar que este lab instaló el paquete del sistema
  ansible.builtin.copy:
    dest: "{{ lab_dir }}/state/paquete-instalado-por-el-lab"
    mode: "0644"
    content: "{{ paquete_sistema }} instalado por 05_lab_ansible_roles_plantillas_y_factos\n"
  when: paquete_instalacion is changed and not ansible_check_mode
EOF

# --- Rol tarea_web: plantillas y facts --------------------------------------
cat <<'EOF' > playbooks/roles/tarea_web/defaults/main.yml
---
# Valores por defecto: se pueden sobreescribir desde group_vars o la jugada.
tarea_web_dir: "{{ lab_dir }}/web"
tarea_web_banner: "TaskFlow"
EOF

cat <<'EOF' > playbooks/roles/tarea_web/tasks/main.yml
---
- name: Asegurar el directorio de la aplicación
  ansible.builtin.file:
    path: "{{ tarea_web_dir }}"
    state: directory
    mode: "0755"

- name: Renderizar el index con plantilla Jinja2
  ansible.builtin.template:
    src: index.html.j2
    dest: "{{ tarea_web_dir }}/index.html"
    mode: "0644"
  notify: Recargar aviso de plantilla

- name: Guardar los facts usados para el reporte
  ansible.builtin.copy:
    dest: "{{ tarea_web_dir }}/facts.json"
    mode: "0644"
    content: |
      {
        "distribution": "{{ ansible_distribution }}",
        "distribution_version": "{{ ansible_distribution_version }}",
        "python": "{{ ansible_python.version.major }}.{{ ansible_python.version.minor }}",
        "hostname": "{{ ansible_hostname }}"
      }
EOF

cat <<'EOF' > playbooks/roles/tarea_web/handlers/main.yml
---
- name: Recargar aviso de plantilla
  ansible.builtin.debug:
    msg: "plantilla index.html.j2 renderizada con facts de {{ ansible_hostname }}"
EOF

cat <<'EOF' > playbooks/roles/tarea_web/templates/index.html.j2
<!doctype html>
<html lang="es">
  <head>
    <meta charset="utf-8" />
    <title>{{ tarea_web_banner }} {{ app_version }}</title>
  </head>
  <body>
    <h1>{{ tarea_web_banner }} {{ app_version }}</h1>
    {# Variables de group_vars/defaults y facts recolectados por ansible #}
    <p>Host: {{ ansible_hostname }}</p>
    <p>Sistema: {{ ansible_distribution }} {{ ansible_distribution_version }}</p>
    <p>Puerto: {{ web_port }}</p>
    <p>Python: {{ ansible_python.version.major }}.{{ ansible_python.version.minor }}</p>
    <p>Paquete instalado: {{ paquete_sistema }}</p>
  </body>
</html>
EOF

# --- Playbook ----------------------------------------------------------------
cat <<'EOF' > playbooks/site.yml
---
- name: Desplegar la aplicación de TaskFlow con roles
  hosts: all
  gather_facts: true

  roles:
    - role: paquete
    - role: tarea_web
EOF

cat <<'EOF' > .ansible-lint
---
profile: production
exclude_paths:
  - state/
  - .taskflow-lab-owner
EOF

cat <<'EOF' > .gitignore
state/*.log
*.retry
EOF

cat <<'EOF' > state/.gitkeep
EOF

cat <<EOF
================================================================
ESCENARIO ANSIBLE LISTO EN: $WORK_DIR
CONSIGNA (roles, plantillas, facts e instalación de paquete con become):
1. Mirá playbooks/roles/paquete/ (apt con become: true + verificación con
   dpkg), playbooks/roles/tarea_web/ (template Jinja2 + facts) y el
   playbook site.yml que los apila en orden.
2. Sintaxis y lint:
   $VENV/bin/ansible-playbook --syntax-check playbooks/site.yml
   $VENV/bin/ansible-lint playbooks/site.yml
3. Ejecutar (instala el paquete $PKG con sudo y renderiza la plantilla):
   $VENV/bin/ansible-playbook playbooks/site.yml
4. Idempotencia: una segunda pasada debe informar changed=0.
5. Validación completa con respuestas:
   REQUIRE_ANSIBLE_LINT=1 bash soluciones/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.answers.sh
6. El paquete $PKG es del SO: para desinstalarlo usá el cleanup del lab
   (sólo lo desinstala si lo instaló este ejercicio):
   bash cleanup/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.cleanup.sh
NO se toca el cluster k3d, el stack de Gitea ni ningún otro paquete.
================================================================
EOF
