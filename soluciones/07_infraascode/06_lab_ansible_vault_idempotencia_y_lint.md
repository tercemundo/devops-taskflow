# Solución — `06_lab_ansible_vault_idempotencia_y_lint.sh`

**Script generador:** `scripts/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.sh`  
**Escenario creado en:** `/tmp/lab-infra-ansible-vault`  
**Tema actual:** variables cifradas con **Ansible Vault**, bloques
**`block`/`rescue`/`always`**, idempotencia estricta (`changed=0`) y lint.

> **Toolchain.** `ansible-core` + `ansible-lint` en el venv compartido
> `/home/devops/devops-taskflow-tools/venvs/ansible` (sólo se instala si falta).
>
> **Alcance.** Sin `become`, sin red y sin cambios en el sistema: todo ocurre
> en `/tmp/lab-infra-ansible-vault`. No se toca el cluster ni el stack de Gitea.
>
> **Secretos.** La contraseña del vault se genera con aleatoriedad del sistema
> dentro del escenario (0600) y **nunca se imprime** (las respuebas verifican
> que no aparezca en ningún log).

---

## 1. Ansible Vault: cifrar variables

`group_vars/all/vaulted.yml` (así se ve en disco):

```text
$ANSIBLE_VAULT;1.1;AES256
353239373434626164...
```

Y en claro, sólo para entenderlo:

```yaml
vault_demo_app_key: "demo-no-real-0000"
vault_demo_sistema_origen: "generador-del-lab"
```

Puntos clave:

| Tema | Detalle |
|---|---|
| Convención de nombres | Las variables cifradas se prefijan con `vault_`: se ve de un vistazo cuáles están protegidas |
| Ubicación | `group_vars/all/` es un **directorio**: todos sus archivos se cargan para el grupo `all`. (Un archivo `vaulted.yml` suelto **no** se cargaría: sólo se auto-cargan los que coinciden con el nombre de un grupo) |
| Contraseña | `.vault-password-file` (0600) dentro del escenario, referenciada en `ansible.cfg` con `vault_password_file =` |
| Cifrado | `ansible-vault encrypt --encrypt-vault-id default --vault-password-file …` |
| Descifrado | `ansible-vault view` (sin mostrar el valor), o automático al ejecutar el playbook |

```bash
cd /tmp/lab-infra-ansible-vault
VENV=/home/devops/devops-taskflow-tools/venvs/ansible

# Sólo comprobar que es legible, sin mostrar el contenido:
$VENV/bin/ansible-vault view --vault-password-file .vault-password-file \
  group_vars/all/vaulted.yml > /dev/null && echo 'vault legible'
```

El playbook usa la variable cifrada con un `assert` que **no imprime el valor**:

```yaml
- name: Verificar que la variable cifrada está definida
  ansible.builtin.assert:
    that:
      - vault_demo_app_key is defined
      - vault_demo_app_key | length > 0
    success_msg: "variable cifrada disponible (valor no mostrado)"
```

---

## 2. Bloques `block` / `rescue` / `always`

Estructura de `playbooks/site.yml`:

```yaml
tasks:
  - name: Crear el directorio de la aplicación     # FUERA del block
    ansible.builtin.file: { ... }

  - name: Bloque principal de despliegue
    block:
      - assert (variable cifrada)
      - copy  (config.yml)
      - stat  (registro)
      - fail  cuando forzar_fallo = true
      - assert (resultado)
    rescue:
      - debug: "RESCATE EJECUTADO: se activó la contingencia"
      - copy  (contingencia.txt)
    always:
      - copy  (auditoria.txt)                      # SIEMPRE corre
```

| Bloqué | Cuándo corre | Para qué sirve |
|---|---|---|
| `block` | En orden; si uno falla, salta a `rescue` | Agrupar tareas con una semántica de "todo o contingencia" |
| `rescue` | Sólo si el `block` falló | Manejar el error: notificar, dejar contingencia, reintentar |
| `always` | **Siempre**, haya fallo o no | Auditoría, limpieza, liberar bloqueos |

Notas importantes:

- El directorio se crea **antes** del `block`: si el `block` fallara en su
  primera tarea, `rescue` y `always` necesitan dónde escribir.
- Con `-e forzar_fallo=true` el `fail` salta el resto del `block` y entra el
  `rescue`; el playbook **termina con exit 0** porque el error fue manejado.
- `rescued=1` en el recap es la señal de que `rescue` corrió;
  `failed=0` es innegociable.

---

## 3. Idempotencia estricta

```bash
$VENV/bin/ansible-playbook playbooks/site.yml   # 1ª pasada
$VENV/bin/ansible-playbook playbooks/site.yml   # 2ª pasada
$VENV/bin/ansible-playbook playbooks/site.yml -e forzar_fallo=true  # demostración
```

Salidas reales:

```text
1ª pasada:  ok=6  changed=3  failed=0  skipped=1  rescued=0
2ª pasada:  ok=6  changed=0  failed=0  skipped=1  rescued=0   ← estricto
rescue:     ok=7  changed=1  failed=0  skipped=0  rescued=1   (exit 0)
tras rescue: ok=6 changed=0  failed=0  skipped=1  rescued=0
```

- `changed=3` en la primera: directorio, `config.yml` y `auditoria.txt`.
- **`changed=0`** en la segunda: idempotencia estricta.
- `skipped=1` es el `fail` con `forzar_fallo=false` (condición falsa).
- Después del rescue, la pasada normal vuelve a `changed=0`.

---

## 4. Lint (perfil `production`)

```bash
$VENV/bin/ansible-playbook --syntax-check playbooks/site.yml
$VENV/bin/ansible-lint playbooks/site.yml
```

```text
Passed: 0 failure(s), 0 warning(s) in 1 files processed of 1 encountered.
Profile 'production' was required, and it passed.
```

El perfil `production` exige, entre otras cosas: FQCN completo
(`ansible.builtin.*`), nombres de tarea en mayúscula inicial, `mode`
explícito en `file`/`copy`, y sin comandos crudos. El nombre en minúscula
(`provocar un fallo…`) rompía `name[casing]`: quedó corregido.

---

## 5. Validación con las respuestas

```bash
bash scripts/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.sh
REQUIRE_ANSIBLE_LINT=1 \
  bash soluciones/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.answers.sh
```

Salida final:

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario y toolchain |
| 1 | Vault cifrado (encabezado `$ANSIBLE_VAULT`), sin texto plano, permisos 0600, descifrable **sin mostrar valor**, sin secretos en `vars.yml` |
| 2 | `block` + `rescue` + `always`, `forzar_fallo`, sin `become`, sin `shell`/`command` |
| 3 | `--syntax-check`; `ansible-lint` → `0 failure(s)` (con `REQUIRE_ANSIBLE_LINT=1`) |
| 4 | 1ª pasada `changed >= 1`; 2ª pasada **`changed=0`** |
| 5 | `-e forzar_fallo=true` → exit 0, `RESCATE EJECUTADO`, `rescued=1`, contingencia + auditoría; después `changed=0` |
| 6 | La contraseña **no aparece en ningún log**, rutas acotadas, archivos ignorados por git |

Corridas verificadas: 2 seguidas + ciclo frío + tras cleanup.

---

## 6. Limpieza

```bash
bash cleanup/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.cleanup.sh
```

- Primera vez: elimina `/tmp/lab-infra-ansible-vault` (112 K) **junto con la
  contraseña local del vault** y lo informa.
- Segunda vez: responde que no existe y no consulta nada más (idempotente).
- Con marca ajena: **se niega** y preserva el directorio (probado).
- **No borra** el venv de Ansible, ni el cluster, ni el stack de Gitea.
  No hubo `become`: no hay nada que revertir en el sistema.

---

## 7. Qué sigue en el módulo

Con este lab cierra `07_infraascode`: 6 ejercicios de Terraform y Ansible
(01–06) con generadores, soluciones y cleanups.
