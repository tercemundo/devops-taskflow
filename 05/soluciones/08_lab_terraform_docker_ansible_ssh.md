# Solución — `08_lab_terraform_docker_ansible_ssh.sh`

**Script generador:** `05/scripts/08_lab_terraform_docker_ansible_ssh.sh`
**Escenario creado en:** `/tmp/lab-infra-tf-docker-ssh`
**Tema:** integración completa **Terraform → Docker → Ansible → SSH**: Terraform
crea un contenedor sin SSH, Ansible lo instala desde el docker engine y desde
el host se entra por SSH a escribir `entramos desde docker`.

> **Toolchain.** Terraform se instala sólo si falta (SHA256 verificado), el
> venv de Ansible se crea sólo si falta, y las colecciones `community.docker`
> y `ansible.posix` se instalan sólo si faltan. Nada de eso lo borra ningún
> cleanup.
>
> **Alcance.** El `apply` crea **un único contenedor nuevo**: `tf-lab-ssh`
> (imagen `python:3.12-slim`), publicado sólo en `127.0.0.1`. No toca el
> cluster k3d, el stack de Gitea ni ningún otro contenedor.
>
> **Secretos.** El lab genera su **propia** clave ed25519 dentro del escenario
> (`keys/`, permiso `600`) y nunca toca `~/.ssh`. No hay contraseñas en
> ningún archivo.

---

## 1. Generar el escenario

```bash
bash 05/scripts/08_lab_terraform_docker_ansible_ssh.sh
cd /tmp/lab-infra-tf-docker-ssh
find . -type f | sort
```

El generador detecta un **puerto libre** (prueba `2222`, `2223`, …), porque el
`2222` suele estar tomado por el stack de Gitea del curso.

```
==> Verificar colecciones (sólo se instalan si faltan)
  community.docker: ya instalada
  ansible.posix: ya instalada
==> Generar el escenario en /tmp/lab-infra-tf-docker-ssh
  puerto publicado del contenedor: 127.0.0.1:2223 -> 22
  clave SSH del lab: /tmp/lab-infra-tf-docker-ssh/keys/id_ed25519
```

## 2. Terraform crea el contenedor **sin** SSH

`iac/main.tf`:

```hcl
provider "docker" {
  # Sin credenciales: el provider habla con el socket local del docker engine.
}

resource "docker_image" "base" {
  name         = var.image        # python:3.12-slim (trae python3 para Ansible)
  keep_locally = true
}

resource "docker_container" "lab" {
  name    = var.container_name    # tf-lab-ssh
  image   = docker_image.base.image_id
  command = ["sleep", "infinity"] # slim no tiene servicio que lo mantenga vivo

  ports {
    internal = 22
    external = var.ssh_host_port  # puerto libre detectado (2222/2223/…)
    ip       = "127.0.0.1"        # nunca expuesto a la red
  }

  labels {
    label = "lab"
    value = var.owner             # 08_lab_terraform_docker_ansible_ssh
  }
}
```

```bash
cd /tmp/lab-infra-tf-docker-ssh/iac
terraform init && terraform validate && terraform plan
terraform apply -auto-approve
terraform state list
terraform output
```

Estado esperado (2 recursos) y el chequeo previo a Ansible:

```text
docker_container.lab
docker_image.base

container_name = "tf-lab-ssh"
ssh_port       = 2223
imagen         = "sha256:5b5fe805d367…"

  sshd NO instalado (correcto)
  puerto 22 cerrado (correcto)
```

**Ese chequeo es la clave del ejercicio:** el contenedor nace y sigue sin SSH
durante todo el ciclo de vida de Terraform. Nadie lo instaló en la imagen.

## 3. Ansible instala SSH por el docker engine

`inventory.yml`:

```yaml
all:
  hosts:
    contenedor:
      ansible_connection: community.docker.docker   # -> docker exec
      ansible_host: tf-lab-ssh
      ansible_user: root
```

No hay IP ni puerto: Ansible entra al contenedor **por el socket de Docker**,
igual que un `docker exec`. Por eso puede trabajar aunque el `22` todavía
esté cerrado.

Tareas principales de `playbook.yml`:

| Tarea | Qué resuelve |
|---|---|
| `apt: name=openssh-server` | la instalación real (y el `update_cache`) |
| `user: name=devops` | el usuario que va a entrar por SSH |
| `file: /run/sshd`, `/etc/ssh` | sshd necesita `/run/sshd` para su pid |
| `command: ssh-keygen -A` con `creates:` | host keys (idempotente) |
| `ansible.posix.authorized_key` | la clave pública del lab en `authorized_keys` |
| `command: /usr/sbin/sshd` con `creates:` | **no hay systemd** dentro del contenedor: se arranca a mano |
| `bash -c "exec 3<>/dev/tcp/…"` con `retries` | espera a que sshd escuche y lee el banner |

```bash
cd /tmp/lab-infra-tf-docker-ssh
export LC_ALL=C.UTF-8 PYTHONWARNINGS=ignore
V=/home/devops/devops-taskflow-tools/venvs/ansible/bin
$V/ansible-playbook -i inventory.yml playbook.yml
```

Primera pasada (instala de verdad) y segunda (idempotencia):

```text
TASK [Instalar openssh-server] ***************
changed: [contenedor]
TASK [Arrancar sshd (el contenedor no tiene systemd)] ***
changed: [contenedor]
PLAY RECAP *********************************************************************
contenedor  : ok=12  changed=4  unreachable=0  failed=0  ...

TASK [Arrancar sshd (el contenedor no tiene systemd)] ***
skipping: [contenedor]
PLAY RECAP *********************************************************************
contenedor  : ok=12  changed=0  unreachable=0  failed=0  ...
```

> **Locale.** En esta VM el `LC_*` del usuario apunta a `es_AR.UTF-8`, que no
> está generado, y Ansible aborta con *could not initialize the preferred
> locale*. El script exporta `LC_ALL=C.UTF-8`, que sí existe.

## 4. Entrar por SSH y escribir el mensaje

```bash
cd /tmp/lab-infra-tf-docker-ssh
ssh -i keys/id_ed25519 -p 2223 \
    -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile=known_hosts \
    -o PasswordAuthentication=no devops@127.0.0.1 \
    'echo "entramos desde docker" | tee /tmp/mensaje'
```

```text
  fingerprint del host key del contenedor:
    3072 SHA256:Pcofgv64dYB6HK8ZwLgEkRm0G6/TMmssu5FYlyNnrcI [127.0.0.1]:2223 (RSA)
    256 SHA256:EzGKCeB/97xfeXDEhRfqy3Q9GY4iFFJ7JSLj8yJ9ADg [127.0.0.1]:2223 (ECDSA)
    256 SHA256:o+v8UxoeY5AwlViQbYdWETYlf6qbeS5rt56QiREF9kY [127.0.0.1]:2223 (ED25519)
  entramos desde docker
    --- quién entró: devops@eaff98508b79
  verificado desde el host: /tmp/mensaje contiene "entramos desde docker"
```

Autenticación **por clave** (sin password), host key verificada contra
`known_hosts` propio del escenario, y el mensaje queda persistido en
`/tmp/mensaje` del contenedor.

## 5. Respuestas verificables

```bash
bash 05/soluciones/08_lab_terraform_docker_ansible_ssh.answers.sh
```

Verifica, entre otras cosas:

- toolchain (Terraform, Docker, venv, `community.docker`, `ansible.posix`);
- que los `.tf` **no contengan** passwords, secretos ni tokens;
- que el estado gestione **exactamente 2 recursos** y el `label lab` coincida;
- que el puerto publicado esté en `127.0.0.1` (nada de `0.0.0.0`);
- que la 1ª pasada haya tenido `changed >= 1` y la 2ª `changed=0`;
- que `sshd`, el usuario y el `authorized_keys` existan dentro del contenedor;
- que la sesión SSH escriba exactamente `entramos desde docker`;
- que **ningún contenedor ajeno** haya cambiado antes/después.

## 6. Limpieza (destrucción real, con confirmación)

```bash
bash 05/cleanup/08_lab_terraform_docker_ansible_ssh.cleanup.sh
```

- Muestra el objeto exacto (nombre, id, label, estado, puertos, motivo) y
  **pide confirmación**: escribí `si` para destruir, o pasá `--yes`.
- Corre `terraform destroy` y **verifica** que el contenedor desapareció.
- Borra `/tmp/lab-infra-tf-docker-ssh` (con guarda de propiedad).
- **No borra** Terraform, el venv de Ansible, las colecciones, la imagen
  `python:3.12-slim`, el cluster k3d ni el stack de Gitea.

Sin `terraform.tfstate` (o sin la marca del lab) no destruye nada.

## 7. Qué sigue en el módulo

- `05_lab_ansible_roles_plantillas_y_factos`: roles, plantillas Jinja2 y hechos.
- `06_lab_ansible_vault_idempotencia_y_lint`: Ansible Vault, `changed=0` y lint.
- `07_lab_generar_proyecto_ansible_debian`: proyecto completo con roles y vault.
