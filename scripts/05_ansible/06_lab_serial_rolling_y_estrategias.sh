#!/usr/bin/env bash
# ============================================================================
# LAB 06 — Ansible: serial, any_errors_fatal, max_fail_percentage y run_once
# Módulo: 05_ansible
# Escenario 100% local: 3 "hosts" lógicos apuntando a localhost con
# ansible_connection=local (no se toca ningún servicio real).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-ansible-serial"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > inventory.yml
all:
  hosts:
    local1:
      ansible_connection: local
      ansible_host: 127.0.0.1
    local2:
      ansible_connection: local
      ansible_host: 127.0.0.1
    local3:
      ansible_connection: local
      ansible_host: 127.0.0.1
EOF

cat << 'EOF' > rolling.yml
---
- name: Despliegue por tandas (rolling) con serial
  hosts: all
  gather_facts: false
  serial: 1                     # de a UN host por tanda
  tasks:
    - name: Marcar que este host fue actualizado
      ansible.builtin.copy:
        content: "actualizado {{ inventory_hostname }}\n"
        dest: "/tmp/lab-ansible-serial/actualizado-{{ inventory_hostname }}.txt"

    - name: "run_once — una tarea global por tanda (migración de DB)"
      ansible.builtin.debug:
        msg: "migración ejecutada UNA sola vez en {{ inventory_hostname }}"
      run_once: true
EOF

cat << 'EOF' > falla-controlada.yml
---
- name: Qué pasa cuando un host falla a mitad del rolling
  hosts: all
  gather_facts: false
  serial: 1
  any_errors_fatal: true        # si un host falla, se frena TODO el despliegue
  tasks:
    - name: Marcar el host como actualizado
      ansible.builtin.copy:
        content: "actualizado {{ inventory_hostname }}\n"
        dest: "/tmp/lab-ansible-serial/falla-{{ inventory_hostname }}.txt"

    - name: Este host simula un fallo de despliegue
      ansible.builtin.command: /bin/false
      when: inventory_hostname == "local2"
EOF

cat << 'EOF' > estrategia-free.yml
---
- name: Estrategia free — cada host avanza a su ritmo (sin lockstep)
  hosts: all
  gather_facts: false
  strategy: free
  tasks:
    - name: Reporte de ejecución libre
      ansible.builtin.debug:
        msg: "{{ inventory_hostname }} ejecuta sin esperar a los demás"
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (serial/rolling, any_errors_fatal, run_once y strategy free):"
echo "1. Rolling de a un host: mirá el orden de las tandas en la salida:"
echo "   ansible-playbook -i inventory.yml rolling.yml"
echo "   # PLAY [despliegue...] se repite por tanda; local1, luego local2..."
echo "   # run_once aparece UNA vez por tanda (no 3 veces)"
echo "2. Falla a mitad del rolling: local2 falla y any_errors_fatal frena"
echo "   el despliegue ANTES de tocar local3:"
echo "   ansible-playbook -i inventory.yml falla-controlada.yml ; echo exit=\$?"
echo "   ls falla-local1.txt falla-local2.txt 2>/dev/null   # existen"
echo "   ls falla-local3.txt 2>/dev/null || echo 'local3 NUNCA se tocó'"
echo "   # exit != 0 y el play aborta: es la forma de NO dejar el fleet"
echo "   # mitad actualizado y mitad roto"
echo "3. max_fail_percentage (alternativa más fina): con serial: 2 podés"
echo "   tolerar que falle 1 de cada N; si supera el % se aborta todo."
echo "4. Estrategia free (comparala con la linear de siempre):"
echo "   ansible-playbook -i inventory.yml estrategia-free.yml"
echo "5. Conceptos:"
echo "   serial: N            -> tandas de N hosts (rolling update)"
echo "   any_errors_fatal     -> un fallo aborta TODO (default: sólo ese host)"
echo "   max_fail_percentage  -> umbral de fallos tolerados por tanda"
echo "   run_once             -> la tarea corre una sola vez por tanda"
echo "   strategy: free|debug -> sin lockstep / paso a paso interactivo"
echo "================================================================="
