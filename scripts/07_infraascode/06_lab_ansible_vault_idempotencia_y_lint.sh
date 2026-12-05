#!/usr/bin/env bash
# ============================================================================
# LAB 06 — Ansible: variables cifradas con Vault, bloques block/rescue/always,
#           idempotencia estricta (changed=0) y lint.
# Genera archivos exclusivamente en /tmp/lab-infra-ansible-vault.
# Instala el toolchain de Ansible en el venv compartido sólo si falta.
# La contraseña del vault se genera localmente con aleatoriedad del sistema y
# NUNCA se imprime en la salida ni se escribe fuera del escenario.
# NO toca el cluster, el stack de Gitea ni el sistema (sin become).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-ansible-vault"
EXPECTED_WORK_DIR="/tmp/lab-infra-ansible-vault"
OWNER="06_lab_ansible_vault_idempotencia_y_lint"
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

# --- Toolchain: venv de Ansible sólo si falta --------------------------------
step "Verificar toolchain de Ansible (se instala sólo si falta)"
if [[ -x "$VENV/bin/ansible-playbook" ]] && [[ -x "$VENV/bin/ansible-vault" ]]; then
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
[[ -x "$VENV/bin/ansible-vault" ]] || die "falta ansible-vault en el venv"

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{group_vars/all,playbooks,state}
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
vault_password_file = /tmp/lab-infra-ansible-vault/.vault-password-file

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

# group_vars/all/ es un DIRECTORIO: todos sus archivos se cargan para el
# grupo all (all.yml como archivo suelto también funcionaría, pero no ambos
# conviven con el mismo nombre de grupo).
cat <<'EOF' > group_vars/all/vars.yml
# Variables visibles. Sin secretos: las respuestas verifican que no haya
# claves con apariencia de password, token o secret.
lab_dir: /tmp/lab-infra-ansible-vault
lab_ambiente: demostracion
web_port: 8080
EOF

# --- Variables cifradas con Vault -------------------------------------------
# Se escriben en claro una sola vez y se cifran en el lugar: no queda texto
# plano en el escenario. El valor es de demostración, no un secreto real.
cat <<'EOF' > group_vars/all/vaulted.yml
---
# Variables CIFRADAS con ansible-vault. El archivo no es legible sin la
# contraseña (.vault-password-file, 0600, generada localmente).
vault_demo_app_key: "demo-no-real-0000"
vault_demo_sistema_origen: "generador-del-lab"
EOF

export PYTHONWARNINGS=ignore
"$VENV/bin/ansible-vault" encrypt \
  --vault-password-file "$VAULT_PW" \
  --encrypt-vault-id default \
  --output group_vars/all/vaulted.yml.tmp \
  group_vars/all/vaulted.yml
mv -- group_vars/all/vaulted.yml.tmp group_vars/all/vaulted.yml
chmod 0600 group_vars/all/vaulted.yml
head -1 group_vars/all/vaulted.yml | grep -q '^\$ANSIBLE_VAULT;' \
  || die "el archivo de variables no quedó cifrado"
rm -f -- group_vars/all/vaulted.yml.tmp

# --- Playbook con block/rescue/always ----------------------------------------
cat <<'EOF' > playbooks/site.yml
---
# block:    ejecuta tareas en orden; si alguna falla, salta a rescue.
# rescue:   maneja el error (contingencia) en lugar de abortar la jugada.
# always:   se ejecuta SIEMPRE, haya error o no (auditoría/limpieza).
- name: Despliegue con block/rescue/always y variables cifradas
  hosts: all
  gather_facts: false

  vars:
    # Cambiable con -e forzar_fallo=true para demostrar el rescue.
    forzar_fallo: false

  tasks:
    # Fuera del block: si el block fallara en su primera tarea, rescue y
    # always necesitan el directorio para poder escribir su contingencia.
    - name: Crear el directorio de la aplicación
      ansible.builtin.file:
        path: "{{ lab_dir }}/app"
        state: directory
        mode: "0755"

    - name: Bloque principal de despliegue
      block:
        - name: Verificar que la variable cifrada está definida
          ansible.builtin.assert:
            that:
              - vault_demo_app_key is defined
              - vault_demo_app_key | length > 0
            success_msg: "variable cifrada disponible (valor no mostrado)"
            fail_msg: "falta la variable cifrada: revisar vault_password_file"

        - name: Publicar el archivo de configuración
          ansible.builtin.copy:
            dest: "{{ lab_dir }}/app/config.yml"
            mode: "0600"
            content: |
              # configuración de demostración (sin secretos reales)
              app_name: taskflow
              app_port: {{ web_port }}
              ambiente: {{ lab_ambiente }}

        - name: Comprobar que el archivo se creó
          ansible.builtin.stat:
            path: "{{ lab_dir }}/app/config.yml"
          register: app_config

        - name: Provocar un fallo para demostrar el rescue
          ansible.builtin.fail:
            msg: "fallo forzado para demostrar el bloque rescue"
          when: forzar_fallo | bool

        - name: Confirmar el resultado del bloque
          ansible.builtin.assert:
            that:
              - app_config.stat.exists
            success_msg: "bloque principal completado"
      rescue:
        - name: Avisar que el bloque principal falló
          ansible.builtin.debug:
            msg: "RESCATE EJECUTADO: se activó la contingencia"
        - name: Publicar el archivo de contingencia
          ansible.builtin.copy:
            dest: "{{ lab_dir }}/app/contingencia.txt"
            mode: "0600"
            content: "el bloque principal falló; contingencia activa\n"
      always:
        - name: Dejar constancia de auditoría (siempre se ejecuta)
          ansible.builtin.copy:
            dest: "{{ lab_dir }}/app/auditoria.txt"
            mode: "0644"
            content: "auditoria: block/rescue/always verificado\n"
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
.vault-password-file
EOF

cat <<'EOF' > state/.gitkeep
EOF

cat <<EOF
================================================================
ESCENARIO ANSIBLE LISTO EN: $WORK_DIR
CONSIGNA (Vault, block/rescue/always, idempotencia estricta y lint):
1. Mirá group_vars/all/vaulted.yml (cifrado, empieza por \$ANSIBLE_VAULT) y
   playbooks/site.yml (block + rescue + always; forzar_fallo activa el rescue).
2. Descifrar SIN mostrar el valor:
   $VENV/bin/ansible-vault view --vault-password-file $VAULT_PW \\
     group_vars/all/vaulted.yml > /dev/null && echo 'vault legible'
3. Sintaxis, lint e idempotencia:
   $VENV/bin/ansible-playbook --syntax-check playbooks/site.yml
   $VENV/bin/ansible-lint playbooks/site.yml
   $VENV/bin/ansible-playbook playbooks/site.yml   # 1a pasada: changed >= 1
   $VENV/bin/ansible-playbook playbooks/site.yml   # 2a pasada: changed=0
4. Demostrar el rescue (sale con exit 0 porque lo maneja):
   $VENV/bin/ansible-playbook playbooks/site.yml -e forzar_fallo=true
5. Validación completa con respuestas:
   REQUIRE_ANSIBLE_LINT=1 bash soluciones/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.answers.sh
6. La contraseña del vault vive en $VAULT_PW (0600, dentro del
   escenario): NO se imprime, NO se copia al repo y el cleanup la borra con
   el resto del escenario.
NO se usa become, no se instala ni desinstala nada, y no se toca el cluster
ni el stack de Gitea.
================================================================
EOF
