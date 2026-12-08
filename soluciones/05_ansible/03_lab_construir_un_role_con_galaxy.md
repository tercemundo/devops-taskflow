# Solución — `03_lab_construir_un_role_con_galaxy.sh`

**Script generador:** `scripts/05_ansible/03_lab_construir_un_role_con_galaxy.sh`
**Escenario creado en:** `/tmp/lab-ansible-role`
**Respuesta ejecutable:** `soluciones/05_ansible/03_lab_construir_un_role_con_galaxy.answers.sh`
**Tema:** cómo se construye un **role** con `ansible-galaxy` y **por qué** usamos roles.

---

## 1. Esqueleto estándar

```bash
ansible-galaxy init roles/tf_web
find roles/tf_web -maxdepth 1 -type d | sort
# defaults/ files/ handlers/ meta/ tasks/ templates/ tests/ vars/
```

Qué va en cada carpeta:

| Carpeta | Contenido |
|---|---|
| `tasks/main.yml` | la lógica del role |
| `templates/` | archivos Jinja2 (`.j2`) |
| `files/` | archivos estáticos para `copy` |
| `handlers/main.yml` | handlers del role |
| `defaults/main.yml` | **API pública**: todas las variables con valores por defecto |
| `vars/main.yml` | variables internas (mayor precedencia que defaults) |
| `meta/main.yml` | autor, licencia, versión mínima, `dependencies` |

## 2. El role completo (mínimo real)

```yaml
# roles/tf_web/tasks/main.yml
- ansible.builtin.file: { path: "{{ tf_web_destino }}", state: directory }
- ansible.builtin.template:
    src: index.html.j2
    dest: "{{ tf_web_destino }}/index.html"
```

```jinja
{# roles/tf_web/templates/index.html.j2 #}
<h1>{{ tf_web_titulo }}</h1>
<p>escuchando en el puerto {{ tf_web_puerto }}</p>
```

```yaml
# roles/tf_web/defaults/main.yml
tf_web_titulo: "TaskFlow (default)"
tf_web_puerto: 80
tf_web_destino: /tmp/lab-ansible-role/salida
```

## 3. Consumir el role (y reutilizarlo)

```yaml
- hosts: localhost
  roles:
    - role: tf_web
      vars:
        tf_web_titulo: "TaskFlow PRODUCCION"
        tf_web_puerto: 8080
```

```bash
ansible-playbook -i inventory.yml site.yml           # PRODUCCION :8080
ansible-playbook -i inventory.yml site-staging.yml   # MISMO role: STAGING :9090
ansible-playbook -i inventory.yml site.yml -e tf_web_puerto=7000   # -e gana a todo
```

Precedencia (de menor a mayor): **defaults del role < vars del role < vars del
play < extra vars (`-e`)**.

## 4. Por qué roles y no un playbook gigante

1. **Unidad empaquetada**: tasks + templates + files + handlers + defaults viajan juntos.
2. **Reutilización**: el mismo role sirve para N entornos cambiando sólo variables.
3. **Compartición y versionado**: se publican en Galaxy o en git; `meta/main.yml`
   declara `dependencies` para componer roles.
4. **API clara**: `defaults/main.yml` documenta cada variable configurable del role.

## 5. Verificación automática

```bash
bash soluciones/05_ansible/03_lab_construir_un_role_con_galaxy.answers.sh
```

## 6. Limpieza

```bash
bash cleanup/05_ansible/03_lab_construir_un_role_con_galaxy.cleanup.sh
```
