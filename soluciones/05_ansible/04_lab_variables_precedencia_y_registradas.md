# Solución — `04_lab_variables_precedencia_y_registradas.sh`

**Script generador:** `scripts/05_ansible/04_lab_variables_precedencia_y_registradas.sh`
**Escenario creado en:** `/tmp/lab-ansible-vars`
**Respuesta ejecutable:** `soluciones/05_ansible/04_lab_variables_precedencia_y_registradas.answers.sh`
**Tema:** precedencia de variables, `register`, `set_fact` y `assert`.

---

## 1. Precedencia observable

El escenario define `APP_ENV` en tres niveles y permite un cuarto por CLI:

```bash
ansible-playbook -i inventory.yml site.yml                  # APP_ENV=play
ansible-playbook -i inventory.yml site.yml -e APP_ENV=extra # APP_ENV=extra
```

De **menor a mayor** (los niveles del lab):

```
group_vars/all  <  variable de host en el inventario  <  vars del play  <  extra vars (-e)
```

La lista completa tiene 22 niveles (de `role defaults` al principio a `extra vars`
al final). Regla práctica: **lo más específico gana**, y `-e` gana a todo.

## 2. `register`: capturar salidas

```yaml
- ansible.builtin.command: hostname
  register: resultado_hostname
  changed_when: false
- ansible.builtin.debug:
    msg: "hostname={{ resultado_hostname.stdout }} rc={{ resultado_hostname.rc }}"
```

El diccionario registrado incluye `stdout`, `stderr`, `rc`, `stdout_lines`… y se
puede usar en `when` (`resultado_hostname.rc == 0`).

## 3. `set_fact`: datos derivados

```yaml
- ansible.builtin.set_fact:
    resumen: "host={{ resultado_hostname.stdout }} env={{ APP_ENV }} cpus={{ ansible_processor_vcpus }}"
```

Construye un dato nuevo combinando variables registradas y facts del host.

## 4. `assert`: validar antes de cambiar nada

```yaml
- ansible.builtin.assert:
    that:
      - APP_ENV in entornos_validos
    fail_msg: "APP_ENV={{ APP_ENV }} no es un entorno válido"
    success_msg: "APP_ENV={{ APP_ENV }} validado correctamente"
```

```bash
ansible-playbook -i inventory.yml site.yml -e APP_ENV=no-existe
# falla con fail_msg y exit != 0, ANTES de cualquier cambio
```

`register` + `set_fact` + `assert` son el trío para pipelines robustos: capturar,
transformar y validar.

## 5. Verificación automática

```bash
bash soluciones/05_ansible/04_lab_variables_precedencia_y_registradas.answers.sh
```

## 6. Limpieza

```bash
bash cleanup/05_ansible/04_lab_variables_precedencia_y_registradas.cleanup.sh
```
