#!/usr/bin/env bash
# ============================================================================
# LAB 02 — Ansible: block / rescue / always, handlers y tags
# Módulo: 05_ansible
# Escenario 100% local (ansible_connection=local): no toca otros hosts.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-blocks"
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
- name: Demo de bloques con manejo de errores
  hosts: localhost
  gather_facts: false
  vars:
    work_dir: /tmp/lab-ansible-blocks
  tasks:
    # 1) BLOCK/RESCUE/ALWAYS: el "try/except/finally" de Ansible
    - name: Bloque principal con rescate
      block:
        - name: Falla si el archivo requerido no existe
          ansible.builtin.command: test -f {{ work_dir }}/archivo-requerido.txt
          changed_when: false
      rescue:
        - name: RESCUE — se ejecuta SOLO si algo del block falló
          ansible.builtin.copy:
            content: "creado por el rescue\n"
            dest: "{{ work_dir }}/archivo-requerido.txt"
        - name: Aviso del rescate
          ansible.builtin.debug:
            msg: "el block falló y el rescue creó el archivo"
      always:
        - name: ALWAYS — corre siempre, haya error o no
          ansible.builtin.debug:
            msg: "esto se imprime siempre (como un finally)"

    # 2) HANDLERS: sólo se disparan cuando una tarea reporta cambio
    - name: Config de la app (notifica al handler si cambia)
      ansible.builtin.copy:
        content: "APP_ENV=production\nLOG_LEVEL=info\n"
        dest: "{{ work_dir }}/app.conf"
      notify: Registrar reinicio de la app

    # 3) TAGS: para correr sólo una parte del playbook
    - name: Reporte de estado
      ansible.builtin.debug:
        msg: "reporte generado en {{ work_dir }}"
      tags: [reporte]
  handlers:
    - name: Registrar reinicio de la app
      ansible.builtin.copy:
        content: "reinicio registrado\n"
        dest: "{{ work_dir }}/handler-ejecutado.txt"
      listen: Registrar reinicio de la app
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (block/rescue/always, handlers y tags):"
echo "0. Toolchain: venv en /tmp/opencode/venv-ansible (o ansible del sistema)"
echo "1. Primera corrida: el block FALLA (no existe archivo-requerido.txt)"
echo "   y el rescue lo crea. El always se imprime igual:"
echo "   ansible-playbook -i inventory.yml site.yml"
echo "2. Segunda corrida: el archivo ya existe -> el block pasa y el"
echo "   rescue NO se ejecuta. ¿Cambió algo más? (idempotencia)"
echo "3. Handlers: la tarea de app.conf notifica al handler SOLO si el"
echo "   contenido cambia. En la 2da corrida no hay cambio -> no se dispara:"
echo "   ls -l handler-ejecutado.txt    # quedó el de la 1ra vez"
echo "4. Modificá app.conf a mano (echo OTRO=1 >> app.conf) y volvé a correr:"
echo "   el copy detecta el cambio y el handler se ejecuta de nuevo."
echo "5. Tags: corré sólo el reporte con:"
echo "   ansible-playbook -i inventory.yml site.yml --tags reporte"
echo "6. Puntos clave:"
echo "   - block agrupa tareas y permite rescue (errores) y always (limpieza)"
echo "   - rescue NO es reintento: es el camino alternativo cuando algo falla"
echo "   - los handlers corren UNA vez al final del play, aunque los notifiquen"
echo "     varias tareas, y sólo si hubo changed"
echo "================================================================="
