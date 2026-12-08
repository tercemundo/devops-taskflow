#!/usr/bin/env bash
# ============================================================================
# LAB 04 — Ansible: precedencia de variables, register, set_fact y assert
# Módulo: 05_ansible
# Escenario 100% local (ansible_connection=local).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-vars"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/group_vars"
cd "$WORK_DIR"

cat << 'EOF' > inventory.yml
all:
  hosts:
    localhost:
      ansible_connection: local
      APP_ENV: inventory      # nivel: variable de HOST en el inventario
EOF

cat << 'EOF' > group_vars/all.yml
---
APP_ENV: group_vars          # nivel: group_vars (más bajo que el inventario)
entornos_validos: [desarrollo, staging, production, extra, play, inventory]
EOF

cat << 'EOF' > site.yml
---
- name: Precedencia de variables y datos registrados
  hosts: localhost
  gather_facts: true
  vars:
    APP_ENV: play            # nivel: vars del PLAY (pisa inventario/group_vars)
  tasks:
    - name: Qué valor ganó y de dónde salió
      ansible.builtin.debug:
        msg: "APP_ENV={{ APP_ENV }} (play > inventory > group_vars; -e gana a todo)"

    - name: REGISTER — guardar la salida de un comando
      ansible.builtin.command: hostname
      register: resultado_hostname
      changed_when: false

    - name: El resultado registrado tiene stdout, rc, stderr...
      ansible.builtin.debug:
        msg: "hostname={{ resultado_hostname.stdout }} rc={{ resultado_hostname.rc }}"

    - name: SET_FACT — construir un dato nuevo a partir de otros
      ansible.builtin.set_fact:
        resumen: "host={{ resultado_hostname.stdout }} env={{ APP_ENV }} cpus={{ ansible_processor_vcpus }}"

    - name: Usar el fact recién creado
      ansible.builtin.debug:
        var: resumen

    - name: ASSERT — validar antes de seguir (fail fast)
      ansible.builtin.assert:
        that:
          - APP_ENV in entornos_validos
        fail_msg: "APP_ENV={{ APP_ENV }} no es un entorno válido"
        success_msg: "APP_ENV={{ APP_ENV }} validado correctamente"
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (precedencia de vars, register, set_fact y assert):"
echo "1. Corré el playbook y mirá qué valor toma APP_ENV:"
echo "   ansible-playbook -i inventory.yml site.yml"
echo "   # -> play   (vars del play pisan a inventory y group_vars)"
echo "2. Forzá el valor con EXTRA VARS (el nivel más alto de todos):"
echo "   ansible-playbook -i inventory.yml site.yml -e APP_ENV=extra"
echo "   # -> extra"
echo "3. El assert valida el entorno. Probá un valor inválido y mirá cómo"
echo "   frena el play ANTES de hacer cualquier cambio:"
echo "   ansible-playbook -i inventory.yml site.yml -e APP_ENV=no-existe"
echo "   # -> fail_msg, exit != 0"
echo "4. Precedencia (de MENOR a MAYOR, los niveles que usa este lab):"
echo "   group_vars/all < host del inventario < vars del play < extra vars (-e)"
echo "   (la lista completa tiene 22 niveles: role defaults al inicio,"
echo "    extra vars al final; documentación: 'Understanding variable precedence')"
echo "5. register + set_fact + assert son el trío para pipelines robustos:"
echo "   register captura datos, set_fact los transforma, assert los valida."
echo "================================================================="
