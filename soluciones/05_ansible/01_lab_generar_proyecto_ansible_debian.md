# Solución — `01_lab_generar_proyecto_ansible_debian.sh`

**Script generador:** `scripts/05_ansible/01_lab_generar_proyecto_ansible_debian.sh`
**Escenario creado en:** `/tmp/lab-ansible-taskflow`
**Tema:** estructura de Roles, plantillas Jinja2 con Ansible Facts, `ansible-vault`, `ansible-lint` e idempotencia (`changed=0`).

> **Toolchain.** El generador instala `ansible-core` + `ansible-lint` en el venv
> compartido `/home/devops/devops-taskflow-tools/venvs/ansible` **sólo si falta**,
> y la colección `community.general` (necesaria para `community.general.ufw`).
> Ningún cleanup lo borra.
>
> **Alcance.** Sin `become` y con `ansible_connection: local`: las tareas de
> hardening se **saltean**, así que no se toca el SSH/firewall real, el cluster
> ni el stack de Gitea. El único efecto es el `.env` renderizado en
> `/tmp/opt-taskflow-demo`.
>
> **Secretos.** El archivo `group_vars/prod/vars.yml` se genera **ya cifrado**
> con Ansible Vault (sin texto plano en disco). La contraseña vive en
> `.vault-password-file` (0600, dentro del escenario) y **nunca se imprime**.

---

## 1. Generar el escenario

```bash
bash scripts/05_ansible/01_lab_generar_proyecto_ansible_debian.sh
cd /tmp/lab-ansible-taskflow
find . -type f | sort
```

```
.
├── ansible.cfg                     # inventario + vault_password_file
├── inventory.yml
├── site.yml
├── group_vars/prod/vars.yml        # CIFRADO ($ANSIBLE_VAULT;1.1;...)
├── .vault-password-file            # 0600, local al escenario
└── roles/
    ├── debian_hardening/
    │   ├── handlers/main.yml
    │   └── tasks/main.yml
    └── taskflow_deploy/
        ├── tasks/main.yml
        └── templates/taskflow.env.j2
```

---

## 2. Entender el inventario

```bash
cd /tmp/lab-ansible-taskflow
VENV=/home/devops/devops-taskflow-tools/venvs/ansible
$VENV/bin/ansible-inventory -i inventory.yml --graph
```

```yaml
debian-staging-01:
  ansible_connection: local    # corre en ESTA máquina, sin SSH
  db_host: mariadb
  db_user: taskuser
  app_port: 8080
```

> **Detalle importante:** como `ansible_connection: local`, todas las tareas del role
> `debian_hardening` llevan `when: ansible_connection != 'local'` ⇒ **se saltean** en
> este lab. Es intencional: queremos practicar hardening sin tocar el SSH/firewall real
> de la máquina en la que estás parado. El `changed=0` final se mide sobre
> `taskflow_deploy`.

---

## 3. Secretos cifrados con Ansible Vault

El generador ya cifró `group_vars/prod/vars.yml`:

```bash
head -1 group_vars/prod/vars.yml     # → $ANSIBLE_VAULT;1.1;AES256  (ilegible)
stat -c '%a %n' .vault-password-file group_vars/prod/vars.yml   # → 600
```

Descifrar **sin mostrar el valor**:

```bash
$VENV/bin/ansible-vault view --vault-password-file .vault-password-file \
  group_vars/prod/vars.yml > /dev/null && echo 'vault legible'
```

Cómo se hizo (por si querés replicarlo a mano):

```bash
# 1) contraseña aleatoria local, 0600
openssl rand -hex 24 > .vault-password-file && chmod 600 .vault-password-file
# 2) escribir el YAML en claro y cifrarlo en el lugar (sin dejar texto plano)
$VENV/bin/ansible-vault encrypt --vault-password-file .vault-password-file \
  --encrypt-vault-id default group_vars/prod/vars.yml
# 3) referenciarla en ansible.cfg → vault_password_file = ... (ya está)
```

Muy importante:

```bash
# El secreto NO debe commitearse en claro:
grep -R "demo-root-0000" . && echo "PELIGRO: secreto en claro" || echo "OK"
grep -F '.vault-password-file' .gitignore   # ya ignorado por el generador
```

---

## 4. Validación estática (`syntax-check` + `ansible-lint`)

```bash
cd /tmp/lab-ansible-taskflow
$VENV/bin/ansible-playbook --syntax-check site.yml
$VENV/bin/ansible-lint site.yml
```

```
Passed: 0 failure(s), 0 warning(s) in 4 files processed of 4 encountered.
Last profile that met the validation criteria was 'production'.
```

Variantes útiles:

```bash
$VENV/bin/ansible-lint -v site.yml                 # verbose
$VENV/bin/ansible-lint --nocolor -p site.yml       # formato path:line:col
$VENV/bin/ansible-playbook --list-tasks site.yml   # tareas resueltas
$VENV/bin/ansible-inventory -i inventory.yml --list
```

Qué suele marcar y cómo arreglarlo:

| Regla | Problema | Fix |
|---|---|---|
| `name[casing]` | Nombre de tarea sin mayúscula inicial | Re-escribir el `name:` |
| `yaml[line-length]` | Línea > 160 chars | Partir la línea |
| `fqcn[action-core]` | Acción sin FQCN | Usar `ansible.builtin.*` (ya está) |
| `risky-file-permissions` | `file`/`template` sin `mode:` | Ya está: `"0750"` / `"0600"` |
| `community.general.ufw` no resuelve | Falta la colección | El generador la instala; o `ansible-galaxy collection install community.general` |

---

## 5. Aplicar: primera pasada y `--check --diff`

Como `ansible.cfg` define `vault_password_file`, **no hace falta `--ask-vault-pass`**.

```bash
# modo simulación (no cambia nada)
$VENV/bin/ansible-playbook site.yml --check --diff

# primera pasada real
$VENV/bin/ansible-playbook site.yml
```

Salida real de la primera pasada:

```
TASK [taskflow_deploy : Crear directorio de despliegue]        changed: [debian-staging-01]
TASK [taskflow_deploy : Renderizar archivo .env ...]           changed: [debian-staging-01]

PLAY RECAP *********************************************************************
debian-staging-01  : ok=3  changed=2  unreachable=0  failed=0  skipped=3
```

`skipped=3` son las tareas de `debian_hardening` (por `ansible_connection local`).

Verificar el artefacto renderizado:

```bash
ls -l /tmp/opt-taskflow-demo/.env     # -rw------- (0600)
cat /tmp/opt-taskflow-demo/.env
```

```
# Generado automaticamente por Ansible para debian-staging-01
# Sistema Operativo detectado: Zorin OS 18
MARIADB_ROOT_PASSWORD=...
MARIADB_DATABASE=taskflow
MARIADB_USER=taskuser
MARIADB_PASSWORD=...
DB_HOST=mariadb
APP_PORT=8080
```

Jinja2 resolvió los **Ansible Facts** (`ansible_distribution`,
`ansible_distribution_version`) y las variables del inventario (`db_user`,
`app_port`).

---

## 6. Idempotencia: segunda corrida con `changed=0`

```bash
$VENV/bin/ansible-playbook site.yml
```

**Resultado real:**

```
PLAY RECAP *********************************************************************
debian-staging-01  : ok=3  changed=0  unreachable=0  failed=0  skipped=3
```

✔ **`changed=0`** → el playbook es idempotente: deja el sistema **igual** que antes.

Comprobación automática:

```bash
$VENV/bin/ansible-playbook site.yml | tee /tmp/run2.log
grep -q 'changed=0' /tmp/run2.log && echo "OK: idempotente" || echo "FALLA"
```

> **Clave de idempotencia:** usá módulos declarativos (`file`, `template`, `apt`,
> `lineinfile`) en vez de `command`/`shell`, porque `command` siempre devuelve `changed`.

---

## 7. Validación con las respuestas

```bash
bash scripts/05_ansible/01_lab_generar_proyecto_ansible_debian.sh
REQUIRE_ANSIBLE_LINT=1 \
  bash soluciones/05_ansible/01_lab_generar_proyecto_ansible_debian.answers.sh
```

Salida final:

```
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, venv, `community.general` y marca de propiedad |
| 1 | Roles, handlers, plantilla con facts, orden en `site.yml`, `vault_password_file`, hardening acotado |
| 2 | Vault cifrado (`$ANSIBLE_VAULT`), sin texto plano, 0600, descifrable **sin mostrar valor** |
| 3 | `--syntax-check`; `ansible-lint` → `0 failure(s)` (con `REQUIRE_ANSIBLE_LINT=1`) |
| 4 | 1ª pasada `changed >= 1` y `skipped >= 1`; 2ª pasada **`changed=0`** |
| 5 | `.env` renderizado con facts reales, 0600, con los valores resueltos |
| 6 | La contraseña **no aparece en ningún log**, rutas acotadas, archivos ignorados por git |

Es **re-ejecutable** (corridas consecutivas verificadas).

---

## 8. Limpieza

```bash
bash cleanup/05_ansible/01_lab_generar_proyecto_ansible_debian.cleanup.sh
```

- Elimina `/tmp/lab-ansible-taskflow` **junto con la contraseña local del vault**
  y las variables cifradas, y el `.env` renderizado en `/tmp/opt-taskflow-demo`.
- Con marca ajena: **se niega** y preserva el directorio (probado).
- Segunda vez: idempotente (no hay nada que limpiar).
- **No borra** el venv de Ansible ni `community.general` (herramientas
  compartidas), ni toca el cluster ni el stack de Gitea.

---

## 9. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `couldn't resolve module/action 'community.general.ufw'` | Falta la colección | El generador la instala; o `ansible-galaxy collection install community.general` |
| `Provided password for vault could not be validated` | Contraseña equivocada | Usá `.vault-password-file` del escenario; o `ansible-vault rekey` |
| `vars.yml` en claro | Se olvidó el `encrypt` | El generador ya lo hace; si no: `ansible-vault encrypt` |
| `skipping: no hosts matched` | Sin `ansible.cfg`/`-i` | Corré desde el escenario (hay `ansible.cfg` con `inventory=`) o usá `-i inventory.yml` |
| `changed=1` siempre en `template` | Contenido no determinista | Fijá `mode:` y evitá fechas dentro del `.j2` |
| Tareas en `skipping` | `when: ansible_connection != 'local'` + inventario `local` | Comportamiento esperado del lab |
