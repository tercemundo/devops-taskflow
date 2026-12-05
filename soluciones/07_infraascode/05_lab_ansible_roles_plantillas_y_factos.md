# Solución — `05_lab_ansible_roles_plantillas_y_factos.sh`

**Script generador:** `scripts/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.sh`  
**Escenario creado en:** `/tmp/lab-infra-ansible-roles`  
**Tema actual:** roles, plantillas Jinja2, facts e **instalación de un paquete
del sistema operativo con `become`**.

> **Toolchain.** El generador instala `ansible-core` y `ansible-lint` en el venv
> compartido `/home/devops/devops-taskflow-tools/venvs/ansible` **sólo si falta**.
> Ningún cleanup lo borra.
>
> **Alcance.** Se instala **un paquete real** del SO: `sl` (5.02-1), con
> `sudo` vía `become: true` y sólo en la tarea que lo necesita. El cleanup lo
> desinstala **únicamente** si el lab dejó su marca de propiedad. No se toca el
> cluster, el stack de Gitea ni ningún otro paquete.

---

## 1. Roles: encapsular playbooks en unidades reutilizables

Un **rol** es un directorio con una convención fija de archivos:

```text
playbooks/roles/
├── paquete/
│   └── tasks/main.yml          # instalación del paquete del SO
└── tarea_web/
    ├── defaults/main.yml       # valores por defecto (mínima precedencia)
    ├── handlers/main.yml       # acciones notificadas (sólo si cambian)
    ├── tasks/main.yml          # directorio, plantilla, reporte de facts
    └── templates/index.html.j2 # plantilla Jinja2
```

`playbooks/site.yml` los apila **en orden**:

```yaml
- name: Desplegar la aplicación de TaskFlow con roles
  hosts: all
  gather_facts: true

  roles:
    - role: paquete        # primero: el paquete del sistema
    - role: tarea_web      # después: la plantilla que lo referencia
```

`ansible.cfg` fija `roles_path = ./playbooks/roles` para que Ansible encuentre
los roles sin rutas absolutas.

---

## 2. Instalar un paquete del sistema operativo

`playbooks/roles/paquete/tasks/main.yml`:

```yaml
- name: Instalar el paquete del sistema operativo
  ansible.builtin.apt:
    name: "{{ paquete_sistema }}"   # sl (desde group_vars)
    state: present
    update_cache: true
  become: true                       # apt necesita root
  register: paquete_instalacion

- name: Verificar con dpkg que el paquete quedó instalado
  ansible.builtin.command:
    cmd: "dpkg-query -W -f=${Status} {{ paquete_sistema }}"
  become: true
  changed_when: false                # sólo lee, no cambia nada
  register: paquete_estado
  when: not ansible_check_mode       # en --check no se ejecutan comandos

- name: Confirmar que dpkg lo reporta como instalado
  ansible.builtin.assert:
    that:
      - "'install ok installed' in paquete_estado.stdout"
  when: not ansible_check_mode
```

Puntos clave:

| Tema | Detalle |
|---|---|
| `state: present` | Declarativo: instala si falta, no reinstala si ya está |
| `become: true` | **Sólo en esta tarea**: `ansible.cfg` tiene `become = False` por defecto; se escala lo mínimo y de forma explícita |
| `changed_when: false` | `dpkg-query` es una lectura: sin eso, marcaría `changed` eternamente |
| `when: not ansible_check_mode` | En `--check` el módulo `command` no corre: sin esto, el assert fallaría con un `stdout` vacío |
| `register` + `assert` | Verificación de estado real, no confianza ciega en el módulo |

**Marca de propiedad del paquete** (lo que permite limpiar sin daño):

```yaml
- name: Registrar que este lab instaló el paquete del sistema
  ansible.builtin.copy:
    dest: "{{ lab_dir }}/state/paquete-instalado-por-el-lab"
    content: "{{ paquete_sistema }} instalado por 05_lab_ansible_roles_plantillas_y_factos\n"
  when: paquete_instalacion is changed and not ansible_check_mode
```

La marca **sólo se escribe si esta corrida instaló el paquete** (`apt`
informó `changed`). Si `sl` ya venía instalado de antes, no hay marca y el
cleanup **no lo toca**.

---

## 3. Plantillas Jinja2 y facts

`playbooks/roles/tarea_web/templates/index.html.j2`:

```jinja2
<title>{{ tarea_web_banner }} {{ app_version }}</title>
<h1>{{ tarea_web_banner }} {{ app_version }}</h1>
<p>Host: {{ ansible_hostname }}</p>
<p>Sistema: {{ ansible_distribution }} {{ ansible_distribution_version }}</p>
<p>Puerto: {{ web_port }}</p>
<p>Python: {{ ansible_python.version.major }}.{{ ansible_python.version.minor }}</p>
<p>Paquete instalado: {{ paquete_sistema }}</p>
```

- **Facts** (`ansible_*`): se recolectan con `gather_facts: true` al inicio
  de la jugada. Son datos reales del host leídos por el módulo `setup`.
- **Variables** (`web_port`, `app_version`, `paquete_sistema`): de
  `group_vars/all.yml`; `tarea_web_banner` y `tarea_web_dir` de los
  `defaults/` del rol.
- El task usa `ansible.builtin.template` y notifica al handler
  `Recargar aviso de plantilla`, que **sólo corre si la plantilla cambió**.

Salida real del render (versión abreviada):

```html
<title>TaskFlow 1.0.0</title>
<h1>TaskFlow 1.0.0</h1>
<p>Host: machine1</p>
<p>Sistema: Zorin OS 18</p>
<p>Puerto: 8080</p>
```

Y el reporte de facts (`web/facts.json`):

```json
{
  "distribution": "Zorin OS",
  "distribution_version": "18",
  "python": "3.12",
  "hostname": "machine1"
}
```

> **Naming del perfil `production`**: `ansible-lint` exige que las variables
> definidas dentro de un rol lleven el prefijo del rol
> (`tarea_web_*`, `paquete_*` en los `register`). Por eso se usan
> `tarea_web_dir`/`tarea_web_banner` y `paquete_estado`/`paquete_instalacion`.

---

## 4. Ejecución e idempotencia

```bash
cd /tmp/lab-infra-ansible-roles
VENV=/home/devops/devops-taskflow-tools/venvs/ansible

$VENV/bin/ansible-playbook --syntax-check playbooks/site.yml
$VENV/bin/ansible-lint playbooks/site.yml          # 0 failure(s), production
$VENV/bin/ansible-playbook playbooks/site.yml      # 1ª pasada
$VENV/bin/ansible-playbook playbooks/site.yml      # 2ª pasada: changed=0
$VENV/bin/ansible-playbook playbooks/site.yml --check
```

Salidas reales:

```text
1ª pasada:  ok=8  changed=4  unreachable=0  failed=0
2ª pasada:  ok=7  changed=0  unreachable=0  failed=0
--check:    changed=0  failed=0
```

`changed=4` en la primera pasada: instalación del paquete, directorio,
plantilla y facts. La segunda da **`changed=0`**: idempotencia. En `--check`,
las tareas de verificación con `when: not ansible_check_mode` se omiten
(`skipped=1`) y nada falla.

---

## 5. Validación con las respuestas

```bash
bash scripts/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.sh
REQUIRE_ANSIBLE_LINT=1 \
  bash soluciones/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.answers.sh
```

Salida final:

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario y toolchain |
| 1 | Roles, handlers, plantilla, orden en `site.yml`, `become` sólo en `paquete`, marca del paquete con `when ... is changed` |
| 2 | `--syntax-check`; `ansible-lint` → `0 failure(s)` (con `REQUIRE_ANSIBLE_LINT=1`) |
| 3 | 1ª pasada real: `failed=0`, `changed >= 1`, handler ejecutado |
| 4 | `sl` instalado (`dpkg` + binario en PATH) y marca dejada si la instaló el lab |
| 5 | Plantilla con hostname, distribución y puerto reales; `facts.json` válido |
| 6 | 2ª pasada: **`changed=0`** |
| 7 | `--check` sin failed y sin cambios |
| 8 | Sin `sudo` fuera de apt, sin secretos, sin credenciales, rutas acotadas |

Es **re-ejecutable** (corridas consecutivas verificadas, con y sin lint).

---

## 6. Limpieza

```bash
bash cleanup/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.cleanup.sh
```

- **Sin marca** → el paquete `sl` **no se toca** y sólo se borra el directorio
  del lab.
- **Con marca** (`state/paquete-instalado-por-el-lab`, que sólo existe si el
  lab instaló el paquete) → muestra el objeto (`paquete sl 5.02-1`, motivo y
  riesgo), lo desinstala con `sudo -n apt-get remove --purge`, verifica y
  borre el directorio.
- Segunda vez: idempotente (no hay nada que limpiar).
- **No borra** el venv de Ansible, ni el cluster, ni el stack de Gitea, ni
  ningún otro paquete.

**Ciclo completo probado:** quitar `sl` → respuestas (instala + deja marca) →
cleanup con marca (desinstala `sl`, borra directorio) → respuestas (recrea) →
todo pasa.

---

## 7. Qué sigue en el módulo

- `06_lab_ansible_vault_idempotencia_y_lint`: Ansible Vault, bloques
  `block/rescue/always`, `changed=0` estricto y lint.
