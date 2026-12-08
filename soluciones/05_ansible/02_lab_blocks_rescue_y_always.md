# Solución — `02_lab_blocks_rescue_y_always.sh`

**Script generador:** `scripts/05_ansible/02_lab_blocks_rescue_y_always.sh`
**Escenario creado en:** `/tmp/lab-ansible-blocks`
**Respuesta ejecutable:** `soluciones/05_ansible/02_lab_blocks_rescue_y_always.answers.sh`
**Tema:** `block` / `rescue` / `always`, handlers y tags.

---

## 1. `block` / `rescue` / `always`: el try/except/finally de Ansible

```yaml
- name: Bloque principal con rescate
  block:
    - ansible.builtin.command: test -f /tmp/lab-ansible-blocks/archivo-requerido.txt
      changed_when: false
  rescue:
    - ansible.builtin.copy:
        content: "creado por el rescue\n"
        dest: /tmp/lab-ansible-blocks/archivo-requerido.txt
  always:
    - ansible.builtin.debug:
        msg: "esto se imprime siempre (como un finally)"
```

- **`block`**: agrupa tareas (comparten `when`, `tags`, `become`, manejo de error).
- **`rescue`**: corre **sólo si algo del block falló**. No es un reintento: es el
  camino alternativo (reparar, revertir, alertar). Si el rescue tiene éxito, el
  play continúa como si nada.
- **`always`**: corre siempre, falle o no (limpieza, reportes).

## 2. Comportamiento observable

```bash
ansible-playbook -i inventory.yml site.yml     # 1ra: block falla -> rescue crea el archivo
ansible-playbook -i inventory.yml site.yml     # 2da: block OK -> rescue NO corre, changed=0
```

| Corrida | block | rescue | always |
|---|---|---|---|
| 1ª (sin archivo) | falla | se ejecuta y crea el archivo | se imprime |
| 2ª (archivo ya existe) | pasa | **no** se ejecuta | se imprime |

## 3. Handlers: notificados sólo ante cambios

```yaml
- ansible.builtin.copy:
    content: "APP_ENV=production\nLOG_LEVEL=info\n"
    dest: /tmp/lab-ansible-blocks/app.conf
  notify: Registrar reinicio de la app     # sólo si el copy reporta changed
```

Los handlers corren **una sola vez al final del play**, aunque los notifiquen
varias tareas. Si nada cambió, no se ejecutan: por eso la 2ª corrida es
`changed=0` y el handler no se dispara. Editá `app.conf` a mano y volvé a correr:
el `copy` detecta la deriva y el handler vuelve a ejecutarse.

## 4. Tags: ejecutar una parte del playbook

```bash
ansible-playbook -i inventory.yml site.yml --tags reporte
```

Corre únicamente las tareas etiquetadas con `reporte` (el bloque principal no
aparece en la salida). Útil para re-ejecutar sólo una fase del despliegue.

## 5. Verificación automática

```bash
bash soluciones/05_ansible/02_lab_blocks_rescue_y_always.answers.sh
```

## 6. Limpieza

```bash
bash cleanup/05_ansible/02_lab_blocks_rescue_y_always.cleanup.sh
```
