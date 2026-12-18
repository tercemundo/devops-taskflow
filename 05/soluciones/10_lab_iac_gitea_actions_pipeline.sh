#!/usr/bin/env bash
# ============================================================================
# LAB 10 — Pipeline de IaC en Gitea Actions (Terraform + Ansible + SSH)
# Genera archivos exclusivamente en /tmp/lab-infra-tf-gitea-actions.
# Instala, sólo si falta: git, curl y python3 en el host; NO instala
# terraform ni ansible en la máquina: los instala el propio pipeline,
# dentro del contenedor efímero del runner.
#
# La idea del lab: el mismo ejercicio de los labs 08 y 09 (Terraform crea un
# contenedor sin ssh, Ansible lo instala desde el docker engine y se entra
# por SSH) vive ahora en un repositorio de Gitea y se lanza a mano con
# workflow_dispatch. El runner es descartable, así que el pipeline se trae
# su toolchain en cada corrida y destruye lo que creó al final.
#
# Usa Docker Engine sólo para verificar que Gitea esté alcanzable; no crea
# contenedores en el host. NO toca el cluster k3d ni el stack de Gitea.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-gitea-actions"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-gitea-actions"
OWNER="10_lab_iac_gitea_actions_pipeline"
REPO_NAME="iac-pipeline"
CONTAINER_NAME="tf-lab-pipeline"
GITEA_URL="http://localhost:3000"
GITEA_HOST="${GITEA_URL#http://}"
WORKFLOW_REL=".gitea/workflows/iac-pipeline.yml"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- Toolchain del host (sólo lo que hace falta para armar el repo) --------
step "Verificar toolchain mínima del host"
for comando in git curl python3 ssh-keygen; do
  command -v "$comando" >/dev/null 2>&1 || die "falta $comando en el PATH"
  printf '  %-12s %s\n' "$comando" "$(command -v "$comando")"
done
echo "  NO se necesita terraform ni ansible en este host:"
echo "  los instala el pipeline, dentro del contenedor del runner."

# Gitea: no es requisito para generar el escenario, pero sin él no se puede
# lanzar el pipeline, así que se avisa enseguida.
if curl -fsS -m 4 "$GITEA_URL/api/healthz" >/dev/null 2>&1; then
  printf '  gitea         %s (respondió /api/healthz)\n' "$GITEA_URL"
else
  echo "  AVISO: Gitea no responde en $GITEA_URL."
  echo "         Para levantarlo (stack local del curso):"
  echo "           bash 04/scripts/00_setup_gitea_local.sh"
fi

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 022
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{iac,ansible,bin,.gitea/workflows,state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# ---------------------------------------------------------------------------
# Terraform: la configuración vive en lab.tfvars (mismo contenido que el
# lab 09, con el nombre y el puerto de este pipeline).
# ---------------------------------------------------------------------------
cat <<'EOF' > iac/versions.tf
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}
EOF

cat <<'EOF' > iac/variables.tf
# ============================================================================
# TODA la configuración entra por variables. main.tf no tiene valores
# concretos: sólo declara QUÉ se necesita, con tipo, descripción y
# validación. Los valores están en lab.tfvars (o en -var / -var-file).
# ============================================================================

variable "container_name" {
  description = "Nombre del contenedor que levanta Terraform."
  type        = string
  default     = "tf-lab-pipeline"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,62}$", var.container_name))
    error_message = "container_name debe ser minúsculas, números y guiones (estilo docker)."
  }
}

variable "image" {
  description = "Imagen base. Tiene que traer python3: Ansible entra por docker exec."
  type        = string
  default     = "python:3.12-slim"

  validation {
    condition     = length(var.image) > 0 && can(regex("^[a-z0-9./_-]+:[a-z0-9._-]+$", var.image))
    error_message = "image debe ser un tag válido, por ejemplo python:3.12-slim."
  }
}

variable "ssh_host_port" {
  description = "Puerto del host publicado hacia el 22 del contenedor."
  type        = number

  validation {
    condition     = var.ssh_host_port >= 1024 && var.ssh_host_port <= 65535
    error_message = "ssh_host_port tiene que estar entre 1024 y 65535 (nada de puertos privilegiados)."
  }
}

variable "bind_ip" {
  description = "Interfaz donde se publica el puerto. 127.0.0.1 nunca se expone a la red."
  type        = string
  default     = "127.0.0.1"

  validation {
    condition     = var.bind_ip != "0.0.0.0" && can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}$", var.bind_ip))
    error_message = "bind_ip debe ser una IP válida y distinta de 0.0.0.0: este lab no expone servicios."
  }
}

variable "keep_alive_command" {
  description = "Comando que mantiene vivo al contenedor (no hay servicio que lo haga)."
  type        = list(string)
  default     = ["sleep", "infinity"]
}

variable "labels" {
  description = "Labels aplicados al contenedor. El label 'lab' lo agrega Terraform por merge()."
  type        = map(string)
  default     = {}
}

variable "ssh_user" {
  description = "Usuario que Ansible crea dentro del contenedor y con el que se entra por SSH."
  type        = string
  default     = "devops"

  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,31}$", var.ssh_user))
    error_message = "ssh_user debe ser un nombre de usuario válido en Linux (minúsculas)."
  }
}

variable "ssh_mensaje" {
  description = "Mensaje que Ansible deja en el contenedor y que la sesión SSH escribe al entrar."
  type        = string
  default     = "entramos desde docker"

  validation {
    condition     = length(trimspace(var.ssh_mensaje)) >= 5
    error_message = "ssh_mensaje no puede estar vacío o ser demasiado corto: es la prueba de la integración."
  }
}

variable "owner" {
  description = "Marca de propiedad del ejercicio, aplicada como label. La usa el barrido y el cleanup."
  type        = string
  default     = "10_lab_iac_gitea_actions_pipeline"
}
EOF

cat <<'EOF' > iac/main.tf
provider "docker" {
  # Sin credenciales: el provider habla con el socket del docker engine que
  # el runner le asigna al job. Ese daemon es el del DinD, no el del host.
}

# El contenedor nace SIN ssh. Instalar openssh-server y arrancar sshd es
# tarea de Ansible, que entra por community.docker.docker (docker exec).
resource "docker_image" "base" {
  name         = var.image
  keep_locally = true
}

resource "docker_container" "lab" {
  name    = var.container_name
  image   = docker_image.base.image_id
  command = var.keep_alive_command

  ports {
    internal = 22
    external = var.ssh_host_port
    ip       = var.bind_ip
  }

  # En el provider 3.x labels es un BLOQUE repetible: se llena con dynamic
  # desde el merge. El label "lab" (el que exigen el barrido y el cleanup)
  # se agrega siempre desde var.owner.
  dynamic "labels" {
    for_each = merge(
      { lab = var.owner, managed-by = "terraform" },
      var.labels
    )
    content {
      label = labels.key
      value = labels.value
    }
  }
}
EOF

cat <<'EOF' > iac/outputs.tf
# ============================================================================
# Salidas del pipeline: bin/propagar.sh las lee con `terraform output -raw`
# y con ellas escribe ansible/inventory.yml. Si cambiás lab.tfvars y
# volvés a aplicar, cambian acá y cambia también el inventario.
# ============================================================================

output "container_name" {
  description = "Nombre real del contenedor (lo usa el inventario de Ansible)."
  value       = docker_container.lab.name
}

output "ssh_port" {
  description = "Puerto publicado (lo usa la sesión SSH desde el job)."
  value       = var.ssh_host_port
}

output "bind_ip" {
  description = "Interfaz donde quedó publicado el puerto."
  value       = var.bind_ip
}

output "imagen" {
  description = "Imagen base utilizada."
  value       = docker_image.base.image_id
}

output "ssh_user" {
  description = "Usuario que Ansible tiene que crear (lo usa el playbook)."
  value       = var.ssh_user
}

output "ssh_mensaje" {
  description = "Mensaje que Ansible deja escrito y que el SSH debe escribir."
  value       = var.ssh_mensaje
}
EOF

cat <<'EOF' > iac/lab.tfvars
# ============================================================================
# FICHERO DE VARIABLES DEL PIPELINE — único sitio editable de la infra.
# El mismo del lab 09: nombre, imagen, puerto, IP de enlace, usuario,
# mensaje y etiquetas. terraform init/plan/apply corren con -var-file.
# ============================================================================

# --- Recursos Docker --------------------------------------------------------
container_name = "tf-lab-pipeline"   # nombre del contenedor
image          = "python:3.12-slim"  # imagen base (con python3 para Ansible)
ssh_host_port  = 2242                # puerto publicado hacia el 22
bind_ip        = "127.0.0.1"         # nunca 0.0.0.0: no se expone a la red
keep_alive_command = ["sleep", "infinity"]

# --- Parámetros SSH ---------------------------------------------------------
ssh_user    = "devops"                    # usuario que crea Ansible y con el que entramos
ssh_mensaje = "entramos desde docker"     # lo escribe la sesión SSH y lo deja Ansible

# --- Etiquetas --------------------------------------------------------------
# El label "lab" lo agrega Terraform por merge(): acá no hace falta declararlo.
labels = {
  curso  = "devops-taskflow"
  modulo = "05"
}
EOF

cat <<'EOF' > iac/.gitignore
.terraform/
.terraform.lock.hcl
*.tfstate
*.tfstate.backup
tfplan
EOF

# ---------------------------------------------------------------------------
# Ansible: el PLAYBOOK está versionado en el repo (el código) y el
# INVENTARIO lo genera el pipeline desde los outputs de Terraform (los datos).
# ---------------------------------------------------------------------------
cat <<'EOF' > ansible/playbook.yml
---
# PLAYBOOK VERSIONADO EN EL REPO — la configuración de Ansible.
# Los datos (contenedor, usuario, mensaje, puerto) vienen del inventario
# que el pipeline genera con bin/propagar.sh a partir de los outputs.
# La conexión es por el docker engine (docker exec), no por red: cuando
# arranca, el contenedor no tiene ningún puerto expuesto todavía.
- name: Configurar el contenedor que definió Terraform
  hosts: contenedor
  gather_facts: true

  vars:
    # Clave efímera generada por el job (nunca se versiona).
    # El playbook está en ansible/ y la clave en la raíz del workspace:
    # usamos ../keys/id_ed25519.pub para que el lookup la encuentre.
    pubkey_path: ../keys/id_ed25519.pub

  tasks:
    - name: Mostrar los parámetros que vinieron desde Terraform
      ansible.builtin.debug:
        msg:
          contenedor: "{{ inventory_hostname }}"
          usuario: "{{ ssh_user }}"
          mensaje: "{{ ssh_mensaje }}"
          puerto: "{{ ssh_puerto }}"

    - name: Actualizar el indice de paquetes
      ansible.builtin.apt:
        update_cache: true
        cache_valid_time: 3600

    - name: Instalar openssh-server
      ansible.builtin.apt:
        name: openssh-server
        state: present

    - name: Crear el usuario que va a entrar por SSH
      ansible.builtin.user:
        name: "{{ ssh_user }}"
        shell: /bin/bash
        create_home: true
        state: present

    - name: Asegurar los directorios que sshd necesita
      ansible.builtin.file:
        path: "{{ item }}"
        state: directory
        mode: "0755"
      loop:
        - /run/sshd
        - /etc/ssh

    - name: Generar las host keys si faltan
      ansible.builtin.command: ssh-keygen -A
      args:
        creates: /etc/ssh/ssh_host_ed25519_key

    - name: Copiar la clave publica al usuario del contenedor
      ansible.posix.authorized_key:
        user: "{{ ssh_user }}"
        key: "{{ lookup('file', pubkey_path) }}"
        state: present

    - name: Dejar el mensaje que definio Terraform
      ansible.builtin.copy:
        dest: "/home/{{ ssh_user }}/lab-mensaje.txt"
        content: "{{ ssh_mensaje }}\n"
        owner: "{{ ssh_user }}"
        mode: "0644"

    - name: Arrancar sshd (el contenedor no tiene systemd)
      ansible.builtin.command: /usr/sbin/sshd
      args:
        creates: /run/sshd.pid

    - name: Esperar a que sshd escuche en el puerto 22
      ansible.builtin.command: bash -c "exec 3<>/dev/tcp/127.0.0.1/22"
      register: sshd_check
      changed_when: false
      retries: 10
      delay: 1
      until: sshd_check.rc == 0

    - name: Leer el banner SSH que contesta el contenedor
      ansible.builtin.shell: bash -c "exec 3<>/dev/tcp/127.0.0.1/22; head -c 19 <&3"
      register: sshd_banner
      changed_when: false

    - name: Mostrar el banner
      ansible.builtin.debug:
        msg: "sshd contesta: {{ sshd_banner.stdout }}"
EOF

cat <<'EOF' > bin/propagar.sh
#!/usr/bin/env bash
# ============================================================================
# PROPAGACIÓN: outputs de Terraform -> inventario de Ansible.
# Es el puente del pipeline: lo que define lab.tfvars llega a Ansible sin
# que nadie edite un archivo a mano. Corre dentro del job, con terraform ya
# instalado y el estado ya aplicado.
# ============================================================================
set -euo pipefail

tf() { terraform -chdir=iac output -raw "$1"; }

mkdir -p ansible
cat > ansible/inventory.yml <<YML
---
# INVENTARIO GENERADO POR EL PIPELINE (bin/propagar.sh).
# Cada valor sale de un 'terraform output -raw', que a su vez sale de
# iac/lab.tfvars. No se edita a mano: si cambia lab.tfvars, cambia acá.
# Ojo: en un inventario YAML las variables del host van como claves
# directas, hermanas de ansible_host; un bloque 'vars:' anidado se leería
# como una variable literal llamada "vars".
all:
  hosts:
    contenedor:
      ansible_connection: community.docker.docker
      ansible_host: $(tf container_name)
      ansible_user: root
      ssh_user: $(tf ssh_user)
      ssh_mensaje: "$(tf ssh_mensaje)"
      ssh_puerto: $(tf ssh_port)
      ssh_bind: $(tf bind_ip)
YML

echo "ansible/inventory.yml generado desde los outputs de Terraform:"
sed 's/^/  /' ansible/inventory.yml
EOF
chmod +x bin/propagar.sh

# ---------------------------------------------------------------------------
# EL PIPELINE: workflow de Gitea Actions, sólo manual.
# ---------------------------------------------------------------------------
cat <<EOF > "$WORKFLOW_REL"
# ============================================================================
# PIPELINE DE INFRAESTRUCTURA COMO CÓDIGO — inducción
#
# Se lanza SÓLO a mano (workflow_dispatch) desde Actions → Run workflow.
# Un único job con los pasos de siempre de un pipeline de IaC:
#   barrer restos -> toolchain -> plan -> apply -> propagar -> configurar
#   -> verificar por SSH -> destruir (siempre, aunque falle un paso).
#
# El runner es descartable: no trae terraform ni ansible, así que el
# pipeline se los instala en cada corrida y destruye lo que creó al final.
# ============================================================================
name: iac-pipeline

on:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: iac-pipeline-\${{ gitea.ref }}
  cancel-in-progress: false

env:
  TF_VERSION: "1.17.3"
  LAB_OWNER: "$OWNER"
  CONTAINER_NAME: "$CONTAINER_NAME"

jobs:
  pipeline:
    name: iac-pipeline
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Barrer restos de corridas anteriores (sólo los de este lab)
        shell: bash
        run: |
          set -euo pipefail
          # El DinD del runner sí persiste entre corridas: si una corrida se
          # cortó a mitad, su contenedor queda. Se borra sólo lo que lleva el
          # label de este lab; lo demás no se toca.
          viejos="\$(docker ps -a --filter "label=lab=\$LAB_OWNER" --format '{{.Names}}')"
          if [[ -n "\$viejos" ]]; then
            echo "Restos de corridas anteriores:"
            printf '%s\\n' "\$viejos"
            printf '%s\\n' "\$viejos" | xargs -r docker rm -f
          else
            echo "Sin restos de corridas anteriores."
          fi
          echo "contenedores propios ahora: \$(docker ps -a -q --filter "label=lab=\$LAB_OWNER" | wc -l)"

      - name: Toolchain efímero (terraform + ansible, sólo en este job)
        shell: bash
        run: |
          set -euo pipefail
          echo "El runner no trae IaC: el pipeline instala su toolchain."
          tmp="\$(mktemp -d)"
          TF_ZIP="terraform_\${TF_VERSION}_linux_amd64.zip"
          curl -fsS -o "\$tmp/\$TF_ZIP" \\
            "https://releases.hashicorp.com/terraform/\${TF_VERSION}/\$TF_ZIP"
          curl -fsS -o "\$tmp/SHA256SUMS" \\
            "https://releases.hashicorp.com/terraform/\${TF_VERSION}/terraform_\${TF_VERSION}_SHA256SUMS"
          (cd "\$tmp" && grep "\$TF_ZIP" SHA256SUMS | sha256sum -c -)
          unzip -oq "\$tmp/\$TF_ZIP" -d /usr/local/bin
          terraform version | head -1

          python3 -m venv "\$HOME/venv-ansible"
          "\$HOME/venv-ansible/bin/pip" install --quiet --upgrade pip
          "\$HOME/venv-ansible/bin/pip" install --quiet ansible-core
          "\$HOME/venv-ansible/bin/ansible-galaxy" collection install community.docker ansible.posix >/dev/null
          "\$HOME/venv-ansible/bin/ansible-playbook" --version | head -1
          echo "\$HOME/venv-ansible/bin" >> "\$GITHUB_PATH"


      - name: Clave SSH efímera del job (nunca se versiona)
        shell: bash
        run: |
          set -euo pipefail
          mkdir -p keys
          ssh-keygen -t ed25519 -N '' -C "\$LAB_OWNER@pipeline" -f keys/id_ed25519 -q
          chmod 600 keys/id_ed25519
          ls -l keys

      - name: terraform init / validate / plan
        shell: bash
        run: |
          set -euo pipefail
          terraform -chdir=iac init -input=false -no-color
          terraform -chdir=iac validate
          terraform -chdir=iac plan -input=false -no-color -var-file=lab.tfvars -out=tfplan | tail -18

      - name: terraform apply — el contenedor nace sin ssh
        shell: bash
        run: |
          set -euo pipefail
          terraform -chdir=iac apply -input=false -auto-approve -no-color tfplan | tail -14
          docker ps --filter "label=lab=\$LAB_OWNER" --format '{{.Names}} | {{.Image}} | {{.Status}} | {{.Ports}}'
          docker exec "\$CONTAINER_NAME" bash -c \\
            'command -v sshd >/dev/null 2>&1 && echo "ERROR: sshd ya estaba instalado" || echo "sshd NO instalado (correcto)"'
          docker exec "\$CONTAINER_NAME" bash -c \\
            '(exec 3<>/dev/tcp/127.0.0.1/22) 2>/dev/null && echo "ERROR: el puerto 22 ya estaba abierto" || echo "puerto 22 cerrado (correcto)"'

      - name: Propagar los outputs de Terraform al inventario de Ansible
        shell: bash
        run: |
          set -euo pipefail
          bash bin/propagar.sh

      - name: "ansible-playbook (1a pasada: instala openssh-server)"
        shell: bash
        run: |
          set -euo pipefail
          "\$HOME/venv-ansible/bin/ansible-playbook" -i ansible/inventory.yml ansible/playbook.yml | tee run1.log
          grep -Eq 'failed=0' run1.log
          grep -Eq 'changed=[1-9]' run1.log || { echo "ERROR: la 1a pasada no informó cambios"; exit 1; }

      - name: "ansible-playbook (2a pasada: idempotencia, changed=0)"
        shell: bash
        run: |
          set -euo pipefail
          "\$HOME/venv-ansible/bin/ansible-playbook" -i ansible/inventory.yml ansible/playbook.yml | tee run2.log
          grep -Eq 'changed=0' run2.log || { echo "ERROR: la 2a pasada no dio changed=0"; exit 1; }

      - name: Entrar por SSH y escribir el mensaje
        shell: bash
        run: |
          set -euo pipefail
          port="\$(terraform -chdir=iac output -raw ssh_port)"
          user="\$(terraform -chdir=iac output -raw ssh_user)"
          mensaje="\$(terraform -chdir=iac output -raw ssh_mensaje)"
          echo "fingerprint del host key del contenedor:"
          ssh-keyscan -T 5 -p "\$port" 127.0.0.1 2>/dev/null | ssh-keygen -lf - | sed 's/^/  /'
          opts=(-i keys/id_ed25519 -p "\$port" -o StrictHostKeyChecking=accept-new \\
                -o UserKnownHostsFile=.known_hosts -o PasswordAuthentication=no \\
                -o IdentitiesOnly=yes -o BatchMode=yes)
          ssh "\${opts[@]}" "\$user@127.0.0.1" \\
            "echo \\"\$mensaje\\" | tee /tmp/mensaje; echo '  quién entró: '\$(whoami)@\$(hostname)" | sed 's/^/  /'
          leido="\$(ssh "\${opts[@]}" "\$user@127.0.0.1" 'cat /tmp/mensaje')"
          [[ "\$leido" == "\$mensaje" ]] || { echo "ERROR: mensaje leído '\$leido'"; exit 1; }
          echo "verificado desde el host: /tmp/mensaje contiene \\"\$mensaje\\""

      - name: Destruir lo creado (siempre, aunque falle un paso anterior)
        if: always()
        shell: bash
        run: |
          set -uo pipefail
          if [[ -f iac/terraform.tfstate && -x /usr/local/bin/terraform ]]; then
            terraform -chdir=iac destroy -input=false -auto-approve -no-color -var-file=lab.tfvars | tail -10
          else
            echo "Sin estado ni toolchain: nada que destruir."
          fi
          quedan="\$(docker ps -a -q --filter "label=lab=\$LAB_OWNER" | wc -l)"
          echo "contenedores propios restantes: \$quedan"
          [[ "\$quedan" == "0" ]]

      - name: Resultado del pipeline
        if: always()
        shell: bash
        run: 'echo "RESULTADO: PIPELINE DE IAC COMPLETADO"'
EOF

# ---------------------------------------------------------------------------
cat <<'EOF' > .gitignore
.taskflow-lab-owner
state/
run1.log
run2.log
.known_hosts
keys/
EOF

cat <<'EOF' > LEEME.md
# Pipeline de IaC en Gitea Actions

Repo `taskflow/iac-pipeline`: el mismo ejercicio de los labs 08 y 09
(Terraform → Docker → Ansible → SSH) ejecutándose como **pipeline**.

```
.gitea/workflows/iac-pipeline.yml   el pipeline (sólo workflow_dispatch)
iac/lab.tfvars                     la configuración (único sitio editable)
iac/*.tf                           declaraciones + validaciones + outputs
ansible/playbook.yml               el código de Ansible (versionado)
bin/propagar.sh                    outputs de Terraform -> inventory.yml
```

## Cómo se lanza

Sólo a mano, desde la UI: **Actions → `iac-pipeline` → Run workflow**, o por
API con `POST /api/v1/repos/taskflow/iac-pipeline/actions/workflows/iac-pipeline.yml/dispatches`.
No corre en `push` ni en `pull_request`.

## Qué hace cada paso

1. **Barrer restos**: borra contenedores de corridas previas que lleven el
   label de este lab (el DinD del runner persiste; el job, no).
2. **Toolchain efímero**: el runner no trae IaC, así que baja terraform
   (con SHA256 verificado) y arma un venv con ansible-core y las
   colecciones `community.docker` + `ansible.posix`.
3. **Clave SSH efímera**: se genera en el job y nunca se versiona.
4. **plan** con `-var-file=lab.tfvars`.
5. **apply**: el contenedor nace sin ssh (se comprueba).
6. **propagar.sh**: los outputs de Terraform escriben `ansible/inventory.yml`.
7. **ansible-playbook ×2**: instala openssh-server y verifica `changed=0`.
8. **SSH**: entra con la clave del job y escribe el mensaje de `lab.tfvars`.
9. **destroy (`if: always()`)**: destruye lo creado y comprueba que no
   queda ningún contenedor con el label del lab.

## Estado

`iac/terraform.tfstate` vive sólo en el workspace del job, que es
descartable: cada corrida arranca de cero. Por eso el paso 1 barre restos
y por eso el destroy corre siempre.
EOF

# --- Repo git listo para pushear -------------------------------------------
step "Inicializar el repositorio local (se pushea desde la respuesta)"
git init -q -b main
git config user.email "lab@taskflow.invalid"
git config user.name "TaskFlow Lab 10"
git add -A
git -c user.email="lab@taskflow.invalid" -c user.name="TaskFlow Lab 10" \
  commit -qm "lab 10: pipeline de IaC para Gitea Actions"
printf '  commits: %s\n' "$(git rev-list --count HEAD)"

cat <<EOF
============================================================
ESCENARIO LISTO EN: $WORK_DIR
REPO DE GITEA:     ${GITEA_URL#http://}/taskflow/$REPO_NAME (lo crea la respuesta)
PIPELINE:          $WORKFLOW_REL

CONSIGNA (pipeline de IaC en Gitea Actions):
1. Mirá $WORKFLOW_REL: fijate que el único disparador es workflow_dispatch
   (nada corre en push) y que el job es único, con los pasos de siempre:
   barrer, toolchain, plan, apply, propagar, configurar, verificar, destruir.
2. Mirá iac/lab.tfvars: la misma configuración que el lab 09. Nada de eso
   está hardcodeado en el workflow.
3. Mirá bin/propagar.sh: es el puente. Lee los outputs de Terraform y
   escribe ansible/inventory.yml; el playbook sigue versionado en el repo.
4. Lanzá la respuesta (crea el repo en Gitea, pushea y dispara el pipeline):
   bash 05/soluciones/${OWNER}.answers.sh
5. Mirá la corrida en la UI: $GITEA_URL/taskflow/$REPO_NAME/actions
   (Actions → iac-pipeline → Run workflow).
6. Al terminar, destruí el escenario local y, si querés, el repo remoto:
   bash 05/cleanup/${OWNER}.cleanup.sh
NO se instaló terraform ni ansible en este host: el pipeline lo hace adentro
del contenedor del runner. No se tocó el cluster k3d ni el stack de Gitea.
============================================================
EOF
