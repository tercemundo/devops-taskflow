#!/usr/bin/env bash
# ============================================================================
# LAB 09 — Terraform con fichero de variables y propagación a Ansible
# Genera archivos exclusivamente en /tmp/lab-infra-tf-vars.
# Instala, sólo si falta: Terraform en el toolchain y las colecciones
# community.docker y ansible.posix en el venv compartido de Ansible.
#
# La idea del lab: TODO lo configurable vive en iac/lab.tfvars. Terraform
# publica esos valores como outputs y el script los propaga al inventario y
# al playbook de Ansible, que son los que finalmente configuran el contenedor.
#
# Usa Docker Engine (grupo docker). NO toca el cluster k3d ni el stack de Gitea.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-vars"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-vars"
OWNER="09_lab_terraform_variables_y_propagacion_a_ansible"
CONTAINER_NAME="tf-lab-vars"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
ANSIBLE_VENV="$TOOLS_DIR/venvs/ansible"
TF_BIN=""
TF_VERSION="${TF_VERSION:-1.17.3}"
VARS_REL="iac/lab.tfvars"
VARS_FILE="lab.tfvars"
MENSAJE_DEFAULT="entramos desde docker"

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

# Ansible con LC_ALL=C.UTF-8: en esta VM el locale del usuario es es_AR.UTF-8
# y no está generado, lo que hace fallar el arranque de ansible con
# "could not initialize the preferred locale".
export LC_ALL=C.UTF-8
# El venv avisa que DSA está deprecado en cada invocación; no es del lab.
export PYTHONWARNINGS=ignore

# --- Toolchain --------------------------------------------------------------
step "Verificar toolchain de Terraform"
for candidato in "$TOOLS_DIR/bin/terraform" "$(command -v terraform || true)" /usr/local/bin/terraform; do
  if [[ -n "$candidato" && -x "$candidato" ]] && "$candidato" version >/dev/null 2>&1; then
    TF_BIN="$candidato"
    break
  fi
done

if [[ -z "$TF_BIN" ]]; then
  command -v curl >/dev/null 2>&1 || die "falta curl para descargar Terraform"
  command -v python3 >/dev/null 2>&1 || die "falta python3 para verificar el checksum"
  mkdir -p "$TOOLS_DIR/bin"
  TF_BIN="$TOOLS_DIR/bin/terraform"
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf -- '$tmp'" EXIT
  zip="$tmp/terraform.zip"
  sums="$tmp/SHA256SUMS"
  name="terraform_${TF_VERSION}_linux_amd64.zip"

  echo "  descargando terraform ${TF_VERSION} desde releases.hashicorp.com"
  curl -fsS -o "$zip" "https://releases.hashicorp.com/terraform/${TF_VERSION}/${name}"
  curl -fsS -o "$sums" "https://releases.hashicorp.com/terraform/${TF_VERSION}/terraform_${TF_VERSION}_SHA256SUMS"

  python3 - "$zip" "$sums" "$name" <<'PY'
import hashlib
import sys
from pathlib import Path

zip_path = Path(sys.argv[1])
sums_path = Path(sys.argv[2])
name = sys.argv[3]
expected = None
for line in sums_path.read_text(encoding="utf-8").splitlines():
    digest, filename = line.split(None, 1)
    if filename.strip() == name:
        expected = digest
if not expected:
    raise SystemExit("el archivo no figuraba en SHA256SUMS")
real = hashlib.sha256(zip_path.read_bytes()).hexdigest()
if real != expected:
    raise SystemExit("checksum distinto: esperado %s, obtenido %s" % (expected, real))
print("  checksum SHA256 verificado contra SHA256SUMS de HashiCorp")
PY

  python3 - "$zip" "$TF_BIN" <<'PY'
import sys
import zipfile
from pathlib import Path

archive, dest = Path(sys.argv[1]), Path(sys.argv[2])
with zipfile.ZipFile(archive) as handle:
    handle.extractall(dest.parent)
dest.chmod(0o755)
print("  instalado: %s" % dest)
PY
fi
[[ -x "$TF_BIN" ]] || die "no se pudo preparar Terraform"
printf '  terraform: %s (%s)\n' "$TF_BIN" "$("$TF_BIN" version | head -1)"

step "Verificar Docker Engine"
command -v docker >/dev/null 2>&1 || die "falta docker en el PATH"
docker info >/dev/null 2>&1 || die "Docker Engine no responde (¿falta el grupo docker o el daemon?)"
printf '  docker: %s\n' "$(docker version --format '{{.Server.Version}}' 2>/dev/null)"

step "Verificar toolchain de Ansible (venv compartido, se crea sólo si falta)"
if [[ ! -x "$ANSIBLE_VENV/bin/ansible-playbook" ]]; then
  command -v python3 >/dev/null 2>&1 || die "falta python3"
  python3 -m venv "$ANSIBLE_VENV"
  "$ANSIBLE_VENV/bin/pip" install --quiet --upgrade pip
  "$ANSIBLE_VENV/bin/pip" install --quiet ansible-core ansible-lint
fi
[[ -x "$ANSIBLE_VENV/bin/ansible-playbook" ]] || die "no se pudo preparar $ANSIBLE_VENV/bin/ansible-playbook"
printf '  ansible-playbook: %s\n' "$("$ANSIBLE_VENV/bin/ansible-playbook" --version 2>/dev/null | head -1)"

step "Verificar colecciones (sólo se instalan si faltan)"
COLLECTIONS="$("$ANSIBLE_VENV/bin/ansible-galaxy" collection list 2>/dev/null | awk '{print $1}')"
for coleccion in community.docker ansible.posix; do
  if printf '%s\n' "$COLLECTIONS" | grep -Fxq "$coleccion"; then
    printf '  %s: ya instalada\n' "$coleccion"
  else
    printf '  %s: instalando...\n' "$coleccion"
    "$ANSIBLE_VENV/bin/ansible-galaxy" collection install "$coleccion" >/dev/null
    printf '  %s: instalada\n' "$coleccion"
  fi
done

# --- Estado previo: no pisar nada ------------------------------------------
step "Verificar que no haya un escenario previo de este lab"
if [[ -f "$WORK_DIR/iac/terraform.tfstate" ]]; then
  die "ya existe estado de este lab en $WORK_DIR/iac; corré antes:
       bash 05/cleanup/${OWNER}.cleanup.sh"
fi
if docker inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
  etiqueta="$(docker inspect -f '{{index .Config.Labels "lab"}}' "$CONTAINER_NAME" 2>/dev/null || true)"
  if [[ "$etiqueta" == "$OWNER" ]]; then
    die "el contenedor $CONTAINER_NAME pertenece a este lab; corré antes:
         bash 05/cleanup/${OWNER}.cleanup.sh"
  fi
  die "ya existe un contenedor llamado $CONTAINER_NAME (de otro ejercicio); no se toca."
fi

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 022
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{iac,keys,state}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# Puerto libre para publicar el 22 del contenedor. Se resuelve acá sólo para
# que el lab no choque con otros servicios: el valor que se usa es el del
# fichero de variables, que es donde queda escrito.
PORT=""
for candidato in 2232 2233 2234 2235 2240 2241 2242 2250 2251 2252; do
  if ! (exec 3<>"/dev/tcp/127.0.0.1/$candidato") 2>/dev/null; then
    PORT="$candidato"
    break
  fi
done
[[ -n "$PORT" ]] || die "no encontré un puerto libre en 2232-2252"
printf '  puerto libre detectado: %s (queda escrito en %s)\n' "$PORT" "$VARS_REL"

# Clave SSH propia del lab: no se toca ~/.ssh del usuario.
if [[ ! -f "$WORK_DIR/keys/id_ed25519" ]]; then
  ssh-keygen -t ed25519 -N "" -C "$OWNER@$(hostname)" -f "$WORK_DIR/keys/id_ed25519" -q
fi
chmod 700 "$WORK_DIR/keys"
chmod 600 "$WORK_DIR/keys/id_ed25519"
printf '  clave SSH del lab: %s\n' "$WORK_DIR/keys/id_ed25519"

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
# TODA la configuración del lab entra por variables. Ningún valor concreto
# vive en main.tf: ahí sólo se declara QUÉ se necesita, con tipo, descripción
# y validación. Los valores concretos están en lab.tfvars (o en -var-file).
# ============================================================================

variable "container_name" {
  description = "Nombre del contenedor que levanta Terraform."
  type        = string
  default     = "tf-lab-vars"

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
  description = "Labels aplicados al contenedor. El label 'lab' es el que el cleanup exige para destruir."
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
  description = "Marca de propiedad del ejercicio, aplicada como label."
  type        = string
  default     = "09_lab_terraform_variables_y_propagacion_a_ansible"
}
EOF

cat <<'EOF' > iac/main.tf
provider "docker" {
  # Sin credenciales: el provider habla con el socket local del docker engine.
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

  # En el provider 3.x labels es un BLOQUE repetible, no un argumento de
  # mapa: se llena con dynamic desde el merge. El label "lab" (el que el
  # cleanup exige para destruir) se agrega siempre desde var.owner, y los
  # que vengan del fichero de variables se suman encima.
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
# Salidas que consumen el resto del pipeline: el script las lee con
# `terraform output -raw` y con ellas escribe el inventario y el playbook
# de Ansible. Si cambiás lab.tfvars y volvés a aplicar, cambian acá y
# cambian también los archivos de Ansible.
# ============================================================================

output "container_name" {
  description = "Nombre real del contenedor (lo usa el inventario de Ansible)."
  value       = docker_container.lab.name
}

output "ssh_port" {
  description = "Puerto publicado (lo usa la sesión SSH desde el host)."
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

# ----------------------------------------------------------------------------
# EL FICHERO DE VARIABLES: único sitio donde se configura el lab.
# ----------------------------------------------------------------------------
cat <<EOF > "$VARS_REL"
# ============================================================================
# FICHERO DE VARIABLES DEL LAB 09 — único sitio editable de todo el ejercicio.
#
# Se carga con:  terraform apply -var-file=$VARS_FILE
# (desde dentro de iac/, que es donde corre terraform con -chdir)
# (Terraform también carga solo cualquier *.tfvars de la raíz, pero acá se
#  pasa explícito para que se vea el flujo.)
#
# Cambiá un valor, aplicá de nuevo y después mirá cómo se refleja en:
#   terraform output            -> los outputs públicos
#   ansible/inventory.yml       -> generado desde container_name
#   ansible/playbook.yml        -> generado desde ssh_user y ssh_mensaje
#   docker inspect              -> nombre, puerto, imagen y labels reales
# ============================================================================

# --- Recursos Docker --------------------------------------------------------
container_name = "$CONTAINER_NAME"   # nombre del contenedor
image          = "python:3.12-slim"  # imagen base (con python3 para Ansible)
ssh_host_port  = $PORT                # puerto publicado hacia el 22
bind_ip        = "127.0.0.1"         # nunca 0.0.0.0: no se expone a la red
keep_alive_command = ["sleep", "infinity"]

# --- Parámetros SSH ---------------------------------------------------------
ssh_user    = "devops"                    # usuario que crea Ansible y con el que entramos
ssh_mensaje = "$MENSAJE_DEFAULT"          # lo escribe la sesión SSH y lo deja Ansible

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

cat <<'EOF' > keys/.keep
EOF

cat <<'EOF' > state/.gitkeep
EOF

# --- Terraform: init/validate/plan/apply con el var-file --------------------
step "terraform init / validate / plan (directorio: $WORK_DIR/iac)"
# Ojo con -chdir: Terraform resuelve -var-file respecto al directorio cambiado,
# por eso se pasa "lab.tfvars" y no "iac/lab.tfvars".
"$TF_BIN" -chdir="$WORK_DIR/iac" init -input=false >/dev/null
"$TF_BIN" -chdir="$WORK_DIR/iac" validate
printf '  fichero de variables: %s\n' "$WORK_DIR/$VARS_REL"
"$TF_BIN" -chdir="$WORK_DIR/iac" plan -input=false -no-color -var-file="$VARS_FILE" -out=tfplan | tail -14

step "Estado ANTES de Ansible: el contenedor tiene que salir sin ssh"
"$TF_BIN" -chdir="$WORK_DIR/iac" apply -input=false -auto-approve -no-color tfplan | tail -8
printf '  contenedor: %s\n' "$(docker ps --filter "name=$CONTAINER_NAME" --format '{{.Names}} | {{.Image}} | {{.Status}} | {{.Ports}}')"
docker exec "$CONTAINER_NAME" bash -c 'command -v sshd >/dev/null 2>&1 && echo "  ERROR: sshd ya estaba instalado" || echo "  sshd NO instalado (correcto)"'
docker exec "$CONTAINER_NAME" bash -c '(exec 3<>/dev/tcp/127.0.0.1/22) 2>/dev/null && echo "  ERROR: el puerto 22 ya estaba abierto" || echo "  puerto 22 cerrado (correcto)"'

# --- Propagación: outputs de Terraform -> archivos de Ansible ---------------
step "Propagar los outputs de Terraform a los archivos de Ansible"
tfout() { "$TF_BIN" -chdir="$WORK_DIR/iac" output -raw "$1"; }

O_CONTAINER="$(tfout container_name)"
O_PORT="$(tfout ssh_port)"
O_BIND="$(tfout bind_ip)"
O_USER="$(tfout ssh_user)"
O_MENSAJE="$(tfout ssh_mensaje)"
O_IMAGEN="$(tfout imagen)"

# Evidencia de lo que salió de Terraform, para compararlo contra lo que
# terminó en los archivos de Ansible y contra el contenedor real.
{
  printf 'container_name=%s\n' "$O_CONTAINER"
  printf 'ssh_port=%s\n' "$O_PORT"
  printf 'bind_ip=%s\n' "$O_BIND"
  printf 'ssh_user=%s\n' "$O_USER"
  printf 'ssh_mensaje=%s\n' "$O_MENSAJE"
  printf 'imagen=%s\n' "$O_IMAGEN"
} > "$WORK_DIR/state/outputs.env"
sed 's/^/  /' "$WORK_DIR/state/outputs.env"

mkdir -p "$WORK_DIR/ansible"

cat <<EOF > "$WORK_DIR/ansible/inventory.yml"
---
# INVENTARIO GENERADO DESDE TERRAFORM.
# Cada valor viene de un 'terraform output -raw' de iac/outputs.tf, que a su
# vez sale del fichero de variables iac/lab.tfvars. No hay nada escrito a mano
# acá: si cambiás lab.tfvars y aplicás de nuevo, este archivo se regenera.
#
# Ojo: en un inventario YAML las variables del host van como claves directas,
# hermanas de ansible_host. Un bloque 'vars:' anidado bajo el host se leería
# como una variable literal llamada "vars".
all:
  hosts:
    contenedor:
      ansible_connection: community.docker.docker
      ansible_host: $O_CONTAINER
      ansible_user: root
      # Lo que Ansible necesita saber para configurar el contenedor:
      ssh_user: $O_USER
      ssh_mensaje: "$O_MENSAJE"
      ssh_puerto: $O_PORT
      ssh_bind: $O_BIND
      imagen_esperada: "$O_IMAGEN"
EOF

cat <<EOF > "$WORK_DIR/ansible/playbook.yml"
---
# PLAYBOOK GENERADO DESDE TERRAFORM (inventory y variables por outputs).
# La conexión es por el docker engine (docker exec), no por red: el contenedor
# no tiene ningún puerto expuesto todavía cuando arranca este playbook.
- name: Configurar el contenedor que definió Terraform
  hosts: contenedor
  gather_facts: true

  vars:
    pubkey_path: $WORK_DIR/keys/id_ed25519.pub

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

printf '  inventory.yml  <- container_name (%s)\n' "$O_CONTAINER"
printf '  playbook.yml   <- ssh_user (%s) y ssh_mensaje (%s)\n' "$O_USER" "$O_MENSAJE"

# --- Ansible: instala ssh desde el docker engine ----------------------------
step "ansible-playbook (1a pasada: instala openssh-server y arranca sshd)"
if ! "$ANSIBLE_VENV/bin/ansible-playbook" -i "$WORK_DIR/ansible/inventory.yml" "$WORK_DIR/ansible/playbook.yml" \
    > "$WORK_DIR/state/playbook-run1.log" 2>&1; then
  tail -30 "$WORK_DIR/state/playbook-run1.log" >&2
  die "la primera pasada de Ansible falló"
fi
grep -vE "CryptographyDeprecationWarning|from cryptography" "$WORK_DIR/state/playbook-run1.log" | tail -26
grep -Eq 'changed=[1-9]' "$WORK_DIR/state/playbook-run1.log" \
  || die "la primera pasada no informó cambios (changed >= 1)"

step "ansible-playbook (2a pasada: idempotencia, debe dar changed=0)"
if ! "$ANSIBLE_VENV/bin/ansible-playbook" -i "$WORK_DIR/ansible/inventory.yml" "$WORK_DIR/ansible/playbook.yml" \
    > "$WORK_DIR/state/playbook-run2.log" 2>&1; then
  tail -30 "$WORK_DIR/state/playbook-run2.log" >&2
  die "la segunda pasada de Ansible falló"
fi
tail -6 "$WORK_DIR/state/playbook-run2.log"
grep -Eq 'changed=0' "$WORK_DIR/state/playbook-run2.log" \
  || die "la segunda pasada no informó changed=0"

# --- Entrada por SSH con los parámetros del fichero de variables ------------
step "Entrar por SSH (usuario y mensaje salidos de $VARS_REL)"
printf '  fingerprint del host key del contenedor:\n'
ssh-keyscan -p "$O_PORT" 127.0.0.1 2>/dev/null | ssh-keygen -lf - | sed 's/^/    /'

SSH_OPTS=(-i "$WORK_DIR/keys/id_ed25519" -p "$O_PORT"
  -o StrictHostKeyChecking=accept-new
  -o UserKnownHostsFile="$WORK_DIR/known_hosts"
  -o PasswordAuthentication=no -o IdentitiesOnly=yes -o BatchMode=yes)

ssh "${SSH_OPTS[@]}" "$O_USER@127.0.0.1" \
  "echo \"$O_MENSAJE\" | tee /tmp/mensaje; echo \"  --- quién entró: \$(whoami)@\$(hostname)\"" \
  | sed 's/^/  /'

leido="$(ssh "${SSH_OPTS[@]}" "$O_USER@127.0.0.1" 'cat /tmp/mensaje' 2>/dev/null || true)"
[[ "$leido" == "$O_MENSAJE" ]] || die "el mensaje leído por SSH no coincide: '$leido'"
printf '  verificado desde el host: /tmp/mensaje contiene "%s"\n' "$O_MENSAJE"

# --- Consistencia: tfvars <-> outputs <-> archivos <-> contenedor -----------
step "Verificar que los cuatro lugares dicen lo mismo"
tfvar() { grep -E "^ *$1 " "$WORK_DIR/$VARS_REL" | head -1 | sed 's/.*=[ "]*//;s/".*//;s/ *#.*//'; }
comparar() {
  local clave="$1" esperado="$2" real="$3"
  if [[ "$esperado" == "$real" ]]; then
    printf '  OK  %-16s tfvars="%s" == contenedor="%s"\n' "$clave" "$esperado" "$real"
  else
    printf '  DIF %-16s tfvars="%s" != contenedor="%s"\n' "$clave" "$esperado" "$real"
    return 1
  fi
}
consistencia=0
comparar "container_name" "$(tfvar container_name)" "$(docker inspect -f '{{.Name}}' "$CONTAINER_NAME" | sed 's|^/||')" || consistencia=1
comparar "ssh_host_port"  "$(tfvar ssh_host_port)"  "$(docker inspect -f "{{(index .NetworkSettings.Ports \"22/tcp\" 0).HostPort}}" "$CONTAINER_NAME")" || consistencia=1
comparar "bind_ip"        "$(tfvar bind_ip)"        "$(docker inspect -f "{{(index .NetworkSettings.Ports \"22/tcp\" 0).HostIp}}" "$CONTAINER_NAME" 2>/dev/null || echo n/d)" || consistencia=1
comparar "ssh_user"       "$(tfvar ssh_user)"       "$(docker exec "$CONTAINER_NAME" bash -c 'ls /home | head -1')" || consistencia=1
comparar "ssh_mensaje"    "$(tfvar ssh_mensaje)"    "$(docker exec "$CONTAINER_NAME" cat "/home/$O_USER/lab-mensaje.txt")" || consistencia=1
[[ "$consistencia" == "0" ]] || die "los valores no coinciden entre fichero de variables y contenedor"

cat <<EOF
============================================================
ESCENARIO TERRAFORM + FICHERO DE VARIABLES LISTO EN: $WORK_DIR
CONTENEDOR: $O_CONTAINER (${O_BIND}:${O_PORT} -> 22)

FICHERO ÚNICO DE CONFIGURACIÓN: $WORK_DIR/$VARS_REL

CONSIGNA (variables de Terraform y propagación a Ansible):
1. Mirá $WORK_DIR/$VARS_REL: nombre, imagen, puerto, IP de enlace, usuario
   y mensaje. Ese es el único archivo que cambia; main.tf no tiene valores
   concretos, sólo declaraciones con tipo, descripción y validación.
2. Mirá iac/variables.tf: cada variable tiene su validation block. Probá
   romper una (bind_ip = "0.0.0.0" o ssh_host_port = 80) y corré:
   $TF_BIN -chdir=$WORK_DIR/iac validate -var-file=$VARS_FILE
3. Seguí el valor hasta Ansible:
   $TF_BIN -chdir=$WORK_DIR/iac output
   cat $WORK_DIR/state/outputs.env      # lo que salió de Terraform
   cat $WORK_DIR/ansible/inventory.yml  # container_name copiado acá
   cat $WORK_DIR/ansible/playbook.yml   # ssh_user y ssh_mensaje copiados
4. Cambiá ssh_mensaje o ssh_user en el tfvars, aplicá de nuevo y regenerá
   los archivos de Ansible volviendo a correr este script (o a mano con
   los mismos terraform output -raw).
5. Validación completa con respuestas:
   bash 05/soluciones/${OWNER}.answers.sh
6. Al terminar, destruí lo que creó este lab (contenedor + estado + escenario):
   bash 05/cleanup/${OWNER}.cleanup.sh
NO se tocó el cluster k3d, el stack de Gitea ni ningún contenedor ajeno.
============================================================
EOF
