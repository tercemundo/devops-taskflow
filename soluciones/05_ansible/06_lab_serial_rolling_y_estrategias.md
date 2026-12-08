# Solución — `06_lab_serial_rolling_y_estrategias.sh`

**Script generador:** `scripts/05_ansible/06_lab_serial_rolling_y_estrategias.sh`
**Escenario creado en:** `/tmp/lab-ansible-serial`
**Respuesta ejecutable:** `soluciones/05_ansible/06_lab_serial_rolling_y_estrategias.answers.sh`
**Tema:** `serial` (rolling), `any_errors_fatal`, `max_fail_percentage`, `run_once` y `strategy: free`.

---

## 1. Rolling con `serial`

```yaml
- hosts: all
  serial: 1        # de a UN host por tanda
  tasks:
    - ansible.builtin.copy: { content: "actualizado {{ inventory_hostname }}\n",
        dest: "/tmp/lab-ansible-serial/actualizado-{{ inventory_hostname }}.txt" }
    - ansible.builtin.debug: { msg: "migración ejecutada UNA sola vez" }
      run_once: true
```

El play se repite por tanda (local1, luego local2, luego local3) y `run_once`
aparece **una vez por tanda**. Con `serial: 2` serían tandas de a dos hosts.

## 2. Falla controlada: no dejar el fleet mitad roto

```yaml
- hosts: all
  serial: 1
  any_errors_fatal: true
  tasks:
    - ansible.builtin.copy: { ... dest: ".../falla-{{ inventory_hostname }}.txt" }
    - ansible.builtin.command: /bin/false
      when: inventory_hostname == "local2"
```

```bash
ansible-playbook -i inventory.yml falla-controlada.yml ; echo exit=$?
# exit != 0; existen falla-local1.txt y falla-local2.txt
# falla-local3.txt NO existe: el despliegue se abortó antes de tocar local3
```

- **Default** (`any_errors_fatal: false`): el host que falla sale del play y los
  demás siguen.
- **`any_errors_fatal: true`**: un fallo aborta **todo** el despliegue.
- **`max_fail_percentage: N`**: con tandas de varios hosts, tolera hasta N% de
  fallos por tanda antes de abortar.

## 3. Estrategias de ejecución

```yaml
- hosts: all
  strategy: free    # cada host avanza a su ritmo, sin lockstep
```

`linear` (default) hace que todos los hosts de la tanda ejecuten la misma tarea a
la vez; `free` no espera; `debug` va paso a paso interactivo.

## 4. Verificación automática

```bash
bash soluciones/05_ansible/06_lab_serial_rolling_y_estrategias.answers.sh
```

## 5. Limpieza

```bash
bash cleanup/05_ansible/06_lab_serial_rolling_y_estrategias.cleanup.sh
```
