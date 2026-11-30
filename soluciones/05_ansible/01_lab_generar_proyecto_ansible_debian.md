# Solución — `01_lab_generar_proyecto_ansible_debian.sh`

**Script generador:** `scripts/05_ansible/01_lab_generar_proyecto_ansible_debian.sh`
**Escenario creado en:** `/tmp/lab-ansible-taskflow`
**Tema:** estructura de Roles, plantillas Jinja2 con Ansible Facts, `ansible-vault`, `ansible-lint` e idempotencia (`changed=0`).

---

## 1. Generar el escenario

```bash
bash scripts/05_ansible/01_lab_generar_proyecto_ansible_debian.sh
cd /tmp/lab-ansible-taskflow
find . -type f | sort
```

```
.
├── inventory.yml
├── site.yml
├── group_vars/prod/vars.yml
└── roles/
    ├── debian_hardening/
    │   ├── handlers/main.yml
    │   └── tasks/main.yml
    └── taskflow_deploy/
        ├── tasks/main.yml
        └── templates/taskflow.env.j2
```

### Instalar herramientas (Debian 12)

```bash
sudo apt update
sudo apt install -y ansible-core python3-pip
pip3 install --break-system-packages ansible-lint     # o: sudo apt install -y ansible-lint
ansible --version && ansible-lint --version

# el role usa community.general.ufw → hay que instalar la colección
ansible-galaxy collection install community.general
```

---

## 2. Entender el inventario

```bash
cat inventory.yml
ansible-inventory -i inventory.yml --graph
ansible-inventory -i inventory.yml --list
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

## 3. Paso 1 — validación estática (`ansible-lint`)

```bash
cd /tmp/lab-ansible-taskflow
ansible-lint site.yml
```

Si instalaste de pip sobre Debian 12 puede fallar por dependencias; solución:

```bash
pip3 install --break-system-packages --upgrade ansible-lint
# o el binario del sistema:
sudo apt install -y ansible-lint
```

Variantes útiles:

```bash
ansible-lint -v site.yml                    # verbose
ansible-lint --nocolor -p site.yml          # formato parsable (path:line:col)
ansible-playbook -i inventory.yml site.yml --syntax-check   # chequeo mínimo sin ansible-lint
ansible-inventory -i inventory.yml --list    # valida el inventario
```

Qué suele marcar y cómo arreglarlo:

| Regla | Problema | Fix |
|---|---|---|
| `name[casing]` | Nombre de tarea que no empieza con mayúscula | Re-escribir el `name:` |
| `yaml[line-length]` | Línea > 160 chars | Partir la línea |
| `var-naming[no-jinja]` | `{{ }}` en el nombre de la variable de rol | Quitar el Jinja del key |
| `risky-file-permissions` | `file`/`template` sin `mode:` | Ya está: usan `mode: "0750"` / `"0600"` |
| `fqcn[action-core]` | Acción sin FQCN | Usar `ansible.builtin.file` (ya está) |
| `galaxy[no-changelog]` | Falta `galaxy.yml` en un rol publicable | Ignorar en este lab (`--skip-tags`) |

```bash
ansible-lint site.yml || true     # la consigna pide "correrlo", no necesariamente 0 warnings
```

---

## 4. Paso 2 — cifrar los secretos con Ansible Vault

```bash
ansible-vault encrypt group_vars/prod/vars.yml
# te pide: New Vault password: / Confirm:  (recordá esa clave, la exigís en cada run)
```

Comprobaciones:

```bash
head -2 group_vars/prod/vars.yml    # → $ANSIBLE_VAULT;1.1;utf8   (cifrado, ilegible)
ansible-vault view group_vars/prod/vars.yml --ask-vault-pass
ansible-vault edit   group_vars/prod/vars.yml --ask-vault-pass
ansible-vault encrypt_string 'S3cr3tP@ss2026' --name vault_db_password   # para valores sueltos
```

Muy importante:

```bash
# El secreto NO debe commitearse en claro:
grep -R "CambiaEstoConAnsibleVault2026" . && echo "PELIGRO: secreto en claro" || echo "OK"
echo "group_vars/prod/vars.yml" >> .gitignore   # o versionar SÓLO el archivo cifrado
git check-ignore -v group_vars/prod/vars.yml
```

Para no escribir la contraseña a mano en cada corrida:

```bash
printf 'la-clave-que-elegiste\n' > .vault_pass
chmod 600 .vault_pass
echo '.vault_pass' >> .gitignore
# y ahora: --vault-password-file .vault_pass
```

---

## 5. Paso 3 — modo simulación con `--check --diff`

```bash
ansible-playbook -i inventory.yml site.yml \
  --check --diff \
  --ask-vault-pass
```

Entrada:

```
Vault password:
```

Salida esperada (resumida):

```
PLAY [Aprovisionamiento y Hardening Debian para TaskFlow] *******************
TASK [Gathering Facts] *******************************************************
ok: [debian-staging-01]

TASK [debian_hardening : Instalar paquetes esenciales de seguridad en Debian]
skipping: [debian-staging-01]     ← por el when: ansible_connection != 'local'

TASK [debian_hardening : Configurar reglas base de firewall UFW...]
skipping: [debian-staging-01]

TASK [debian_hardening : Asegurar configuracion SSH sin login de root]
skipping: [debian-staging-01]

TASK [taskflow_deploy : Crear directorio de despliegue /opt/taskflow]
changed: [debian-staging-01]        ← en --check es "hipotético"

TASK [taskflow_deploy : Renderizar archivo .env desde plantilla Jinja2]
--- /tmp/opt-taskflow-demo/.env   (no existe)
+++ /tmp/opt-taskflow-demo/.env   (content)
@@ -0,0 +1,9 @@
+# Generado automaticamente por Ansible para debian-staging-01
+# Sistema Operativo detectado: Debian 12.x
+MARIADB_ROOT_PASSWORD=...
+MARIADB_DATABASE=taskflow
+MARIADB_USER=taskuser
+DB_HOST=mariadb
+APP_PORT=8080

PLAY RECAP *********************************************************************
debian-staging-01          : ok=3    changed=2    unreachable=0    failed=0
```

`--diff` muestra **exactamente** el contenido que se hubiera escrito. **Nada se tocó** todavía.

---

## 6. Paso 4 — aplicar por primera vez

```bash
ansible-playbook -i inventory.yml site.yml --ask-vault-pass
```

Esperado:

```
TASK [taskflow_deploy : Crear directorio de despliegue /opt/taskflow]
changed: [debian-staging-01]

TASK [taskflow_deploy : Renderizar archivo .env desde plantilla Jinja2]
changed: [debian-staging-01]

PLAY RECAP *********************************************************************
debian-staging-01          : ok=5    changed=2    unreachable=0    failed=0    skipped=3
```

Verificar el artefacto:

```bash
ls -l /tmp/opt-taskflow-demo/.env     # -rw------- 1 ... 0600
cat /tmp/opt-taskflow-demo/.env
```

```
# Generado automaticamente por Ansible para debian-staging-01
# Sistema Operativo detectado: Debian 12.x
MARIADB_ROOT_PASSWORD=CambiaEstoConAnsibleVault2026!
MARIADB_DATABASE=taskflow
MARIADB_USER=taskuser
MARIADB_PASSWORD=TaskFlowSecretPassword2026!
DB_HOST=mariadb
APP_PORT=8080
```

Demostración de que Jinja2 resuelve los **Ansible Facts** y las variables del inventario:

```bash
ansible debian-staging-01 -i inventory.yml -m setup -a 'filter=ansible_distribution*' --ask-vault-pass 2>/dev/null \
 || ansible debian-staging-01 -i inventory.yml -m ansible.builtin.setup -a 'filter=ansible_distribution*'
# → ansible_distribution = Debian , ansible_distribution_version = 12.x
```

Esas son las mismas claves que usa `taskflow.env.j2`
(`{{ inventory_hostname }}`, `{{ ansible_distribution }}`, `{{ ansible_distribution_version }}`).

---

## 7. Paso 5 — idempotencia: segunda corrida con `changed=0`

```bash
ansible-playbook -i inventory.yml site.yml --ask-vault-pass
```

**Resultado esperado:**

```
TASK [taskflow_deploy : Crear directorio de despliegue /opt/taskflow]
ok: [debian-staging-01]              ← antes "changed", ahora "ok"

TASK [taskflow_deploy : Renderizar archivo .env desde plantilla Jinja2]
ok: [debian-staging-01]              ← el hash del contenido no cambió

PLAY RECAP *********************************************************************
debian-staging-01          : ok=5    changed=0    unreachable=0    failed=0    skipped=3
```

✔ **`changed=0`** → el playbook es idempotente: dejar la máquina **igual** que antes.

Comprobación automática (sin leer a mano):

```bash
ansible-playbook -i inventory.yml site.yml --ask-vault-pass | tee /tmp/run2.log
grep -q 'changed=0' /tmp/run2.log && echo "OK: idempotente" || echo "FALLA: hay changed>0"
```

### Demostración de que un cambio SÍ se detecta

```bash
ansible-playbook -i inventory.yml site.yml -e "app_port=9090" --ask-vault-pass
# → TASK ... Renderizar archivo .env → changed (cambió APP_PORT)
cat /tmp/opt-taskflow-demo/.env | grep APP_PORT      # 9090
ansible-playbook -i inventory.yml site.yml -e "app_port=9090" --ask-vault-pass | grep changed=
# → changed=0 otra vez (nuevo estado estabilizado)
```

> **Clave de idempotencia:** usá módulos declarativos (`file`, `template`, `apt`, `lineinfile`)
> en vez de `command`/`shell`, porque los `command` siempre devuelven `changed`.

---

## 8. Verificación extra recomendada

```bash
# ¿El playbook parsea todo el YAML?
ansible-playbook -i inventory.yml site.yml --syntax-check --ask-vault-pass

# ¿El rol quedó bien estructurado?
ansible-playbook -i inventory.yml site.yml --list-tasks --ask-vault-pass

# Handlers: probar el notify de "Reiniciar SSH"
grep -R "notify" roles/debian_hardening/tasks/main.yml
# Si quitaras el when de local, tocar /etc/ssh/sshd_config dispararía el handler "Reiniciar SSH"
```

---

## 9. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `ansible: command not found` | No está en el PATH | `sudo apt install ansible-core` / `pip3 install ansible` |
| `couldn't resolve module/action 'community.general.ufw'` | Falta la colección | `ansible-galaxy collection install community.general` |
| `Provided password for vault could not be validate` | Clave equivocada | `ansible-vault view` para probar la clave; o `rekey` |
| `vars.yml` no cifrado en `--check` | Se olvidó el `encrypt` | `ansible-vault encrypt group_vars/prod/vars.yml` |
| `changed=1` siempre en `template` | El contenido cambia (timestamp/fact no determinista) | Fijá el modo (`mode: "0600"`) y evitá fechas dentro del `.j2` |
| Tareas de hardening en `skipping` | `when: ansible_connection != 'local'` + inventario `local` | Comportamiento esperado del lab |
| `ansible-lint` revienta con `ModuleNotFoundError` | Deperdencias del pip en Debian 12 | `pip3 install --break-system-packages -U ansible-lint` |
| El `.env` queda en `0644` | Faltó `mode:` en `template` | Ya está en el YAML: `mode: "0600"` |

---

## 10. Limpieza

```bash
# dejar la máquina como estaba
rm -rf /tmp/opt-taskflow-demo
cd /
rm -rf /tmp/lab-ansible-taskflow
```
