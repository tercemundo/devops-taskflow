# Solución — `09_lab_terraform_variables_y_propagacion_a_ansible.sh`

**Script generador:** `05/scripts/09_lab_terraform_variables_y_propagacion_a_ansible.sh`
**Escenario creado en:** `/tmp/lab-infra-tf-vars`
**Tema:** la misma integración del lab 08, pero **parametrizada**: todo lo
configurable vive en `iac/lab.tfvars`, cada variable tiene tipo, descripción y
`validation`, y los valores llegan hasta Ansible por los `output` de Terraform.

> **Toolchain.** Terraform se instala sólo si falta (SHA256 verificado), el
> venv de Ansible se crea sólo si falta, y las colecciones `community.docker`
> y `ansible.posix` se instalan sólo si faltan. Nada de eso lo borra ningún
> cleanup.
>
> **Alcance.** El `apply` crea **un único contenedor nuevo**: `tf-lab-vars`
> (imagen `python:3.12-slim`), publicado sólo en `127.0.0.1`. No toca el
> cluster k3d, el stack de Gitea ni ningún otro contenedor.
>
> **Secretos.** El lab genera su **propia** clave ed25519 dentro del escenario
> (`keys/`, permiso `600`) y nunca toca `~/.ssh`. No hay contraseñas en
> ningún archivo, tampoco en el fichero de variables.

---

## 1. El fichero de variables: único sitio editable

```bash
bash 05/scripts/09_lab_terraform_variables_y_propagacion_a_ansible.sh
cd /tmp/lab-infra-tf-vars
cat iac/lab.tfvars
```

```
==> Generar el escenario en /tmp/lab-infra-tf-vars
  puerto libre detectado: 2232 (queda escrito en iac/lab.tfvars)
  clave SSH del lab: /tmp/lab-infra-tf-vars/keys/id_ed25519
```

`iac/lab.tfvars` es el **único archivo que hay que tocar**:

```hcl
# --- Recursos Docker --------------------------------------------------------
container_name = "tf-lab-vars"        # nombre del contenedor
image          = "python:3.12-slim"   # imagen base (con python3 para Ansible)
ssh_host_port  = 2232                 # puerto publicado hacia el 22
bind_ip        = "127.0.0.1"          # nunca 0.0.0.0: no se expone a la red
keep_alive_command = ["sleep", "infinity"]

# --- Parámetros SSH ---------------------------------------------------------
ssh_user    = "devops"                # usuario que crea Ansible y con el que entramos
ssh_mensaje = "entramos desde docker" # lo escribe la sesión SSH y lo deja Ansible

# --- Etiquetas --------------------------------------------------------------
labels = {
  curso  = "devops-taskflow"
  modulo = "05"
}
```

En cambio `iac/main.tf` **no contiene ningún valor concreto**: sólo
`var.container_name`, `var.image`, `var.ssh_host_port`, etc. Y
`iac/variables.tf` declara cada una con descripción y validación:

```hcl
variable "bind_ip" {
  description = "Interfaz donde se publica el puerto. 127.0.0.1 nunca se expone a la red."
  type        = string
  default     = "127.0.0.1"

  validation {
    condition     = var.bind_ip != "0.0.0.0" && can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}$", var.bind_ip))
    error_message = "bind_ip debe ser una IP válida y distinta de 0.0.0.0: este lab no expone servicios."
  }
}
```

Hay nueve variables (`container_name`, `image`, `ssh_host_port`, `bind_ip`,
`keep_alive_command`, `labels`, `ssh_user`, `ssh_mensaje`, `owner`) y seis
bloques de `validation` (nombre estilo Docker, tag de imagen, rango de puerto
1024-65535, IP distinta de `0.0.0.0`, nombre de usuario Linux y mensaje no
vacío). El `owner` es el que Terraform aplica como label `lab` con
`merge()`, para que el cleanup siempre encuentre su marca aunque el fichero
traiga otros labels.

## 2. Terraform crea el contenedor **sin** SSH

```bash
cd /tmp/lab-infra-tf-vars
terraform -chdir=iac init
terraform -chdir=iac validate -var-file=lab.tfvars
terraform -chdir=iac plan  -var-file=lab.tfvars
terraform -chdir=iac apply -var-file=lab.tfvars
```

> **Ojo con `-chdir`.** Terraform resuelve `-var-file` respecto al directorio
> al que cambió: desde `-chdir=iac` se pasa `lab.tfvars`, no `iac/lab.tfvars`.

```
==> Estado ANTES de Ansible: el contenedor tiene que salir sin ssh
Outputs:

bind_ip = "127.0.0.1"
container_name = "tf-lab-vars"
imagen = "sha256:46cb7cc2…"
ssh_mensaje = "entramos desde docker"
ssh_port = 2232
ssh_user = "devops"
  contenedor: tf-lab-vars | 46cb7cc2877e | Up Less than a second | 127.0.0.1:2232->22/tcp
  sshd NO instalado (correcto)
  puerto 22 cerrado (correcto)
```

También se comprueba que las validaciones frenan configuraciones rotas:

```bash
sed 's|^bind_ip .*|bind_ip = "0.0.0.0"|' iac/lab.tfvars > /tmp/roto.tfvars
terraform -chdir=iac plan -var-file=/tmp/roto.tfvars
# Error: Invalid value for variable
#   bind_ip debe ser una IP válida y distinta de 0.0.0.0: …
```

## 3. Propagación: `outputs` → inventario y playbook de Ansible

Acá está la parte nueva del lab. El script lee cada output con
`terraform output -raw` y con esos valores **escribe** los dos archivos que
Ansible consume:

```bash
terraform -chdir=iac output -raw container_name   # tf-lab-vars
terraform -chdir=iac output -raw ssh_user         # devops
terraform -chdir=iac output -raw ssh_mensaje      # entramos desde docker
cat /tmp/lab-infra-tf-vars/state/outputs.env      # evidencia de lo que salió
```

`ansible/inventory.yml` (generado):

```yaml
all:
  hosts:
    contenedor:
      ansible_connection: community.docker.docker
      ansible_host: tf-lab-vars        # <- output container_name
      ansible_user: root
      ssh_user: devops                 # <- output ssh_user
      ssh_mensaje: "entramos desde docker"   # <- output ssh_mensaje
      ssh_puerto: 2232                 # <- output ssh_port
      ssh_bind: 127.0.0.1              # <- output bind_ip
      imagen_esperada: "sha256:46cb7cc2…"
```

> En un inventario YAML las variables del host van como **claves directas**,
> hermanas de `ansible_host`. Un bloque `vars:` anidado bajo el host se leería
> como una variable literal llamada `vars`.

`ansible/playbook.yml` (generado) no repite ningún valor: usa
`{{ ssh_user }}`, `{{ ssh_mensaje }}` y el resto de las variables del
inventario. La conexión sigue siendo `community.docker.docker` (`docker exec`).

## 4. Ansible instala SSH y el host entra por SSH

Igual que el lab 08, pero con los parámetros que vinieron del fichero:

```bash
ansible-playbook -i ansible/inventory.yml ansible/playbook.yml   # 1a: changed=5
ansible-playbook -i ansible/inventory.yml ansible/playbook.yml   # 2a: changed=0
```

```
==> Entrar por SSH (usuario y mensaje salidos de iac/lab.tfvars)
  fingerprint del host key del contenedor:
    256 SHA256:O9t/eXyb7Vt/unLVOj/0KP2rNwO68EaRyxrcThzdOWg [127.0.0.1]:2232 (ED25519)
  entramos desde docker
  --- quién entró: devops@tf-lab-vars
  verificado desde el host: /tmp/mensaje contiene "entramos desde docker"
```

## 5. Los cuatro lugares dicen lo mismo

El script cierra con una comprobación cruzada: `lab.tfvars`, los `output` de
Terraform, los archivos de Ansible y el contenedor real tienen que dar el
mismo valor.

```
==> Verificar que los cuatro lugares dicen lo mismo
  OK  container_name  tfvars="tf-lab-vars" == contenedor="tf-lab-vars"
  OK  ssh_host_port   tfvars="2232" == contenedor="2232"
  OK  bind_ip         tfvars="127.0.0.1" == contenedor="127.0.0.1"
  OK  ssh_user        tfvars="devops" == contenedor="devops"
  OK  ssh_mensaje     tfvars="entramos desde docker" == contenedor="entramos desde docker"
```

## 6. Respuestas verificables

```bash
bash 05/soluciones/09_lab_terraform_variables_y_propagacion_a_ansible.answers.sh
```

Recorre ocho pasos (76 verificaciones): toolchain y colecciones · el fichero
como único sitio editable (y `main.tf` sin valores concretos) · outputs ==
tfvars · propagación a `inventory.yml` y `playbook.yml` · el contenedor real
(nombre, puerto, bind, imagen, labels, usuario y mensaje) · `changed=5` y
`changed=0` · entrada por SSH con el usuario y el mensaje del fichero · las
validaciones rechazan `0.0.0.0` y el puerto 80 · guardas de seguridad y
aislamiento de contenedores ajenos. Termina con:

```
RESULTADO: TODAS LAS VERIFICACIONES PASARON
```

## 7. Limpieza (destrucción real, con confirmación)

```bash
bash 05/cleanup/09_lab_terraform_variables_y_propagacion_a_ansible.cleanup.sh
```

Muestra el objeto exacto (nombre, imagen, label, estado, puertos, usuario,
fecha de creación y motivo), pide confirmación (`si`, o `--yes` para no
consultar), verifica el label `lab=09_lab_…` antes de tocar nada, ejecuta
`terraform destroy -var-file=lab.tfvars` y recién entonces borra el escenario.
NO borra Terraform, el venv de Ansible, las colecciones, la imagen
`python:3.12-slim` ni el cluster k3d.

## 8. Qué sigue en el módulo

- **Lab 08** es la versión con todo fijo: sirve para comparar y ver qué
  cambia al mover la configuración a un fichero de variables.
- El módulo 06 (Helm) continúa con la parametrización en otro ecosistema:
  `values.yaml`, `--set` y `values.schema.json`.
