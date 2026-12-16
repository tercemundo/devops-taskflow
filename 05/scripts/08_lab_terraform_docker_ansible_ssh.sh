#!/usr/bin/env bash
# ============================================================================
# LAB 08 — Terraform + Docker + Ansible: SSH instalado por Ansible al contenedor
# Genera archivos exclusivamente en /tmp/lab-infra-tf-docker-ssh.
# Instala, sólo si falta: Terraform en el toolchain, las colecciones
# community.docker y ansible.posix en el venv compartido de Ansible.
# Usa Docker Engine (grupo docker) para crear el contenedor y para que Ansible
# entre por community.docker.docker. NO toca el cluster k3d ni el stack de Gitea.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-docker-ssh"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-docker-ssh"
OWNER="08_lab_terraform_docker_ansible_ssh"
CONTAINER_NAME="tf-lab-ssh"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
ANSIBLE_VENV="$TOOLS_DIR/venvs/ansible"
TF_BIN=""
TF_VERSION="${TF_VERSION:-1.17.3}"
SSH_USER="devops"
MENSAJE="entramos desde docker"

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
# PYTHONWARNINGS=ignore: el venv imprime un aviso de cryptography que no tiene
# nada que ver con las colecciones y ensucia la salida de galaxy.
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

# Puerto libre para publicar el 22 del contenedor (2222 suele estar tomado
# por el stack de Gitea del curso, por eso se busca uno libre de verdad).
PORT=""
for candidato in 2222 2223 2224 2225 2230 2231 2232 2240 2241 2242; do
  if ! (exec 3<>"/dev/tcp/127.0.0.1/$candidato") 2>/dev/null; then
    PORT="$candidato"
    break
  fi
done
[[ -n "$PORT" ]] || die "no encontré un puerto libre en 2222-2242"
printf '  puerto publicado del contenedor: 127.0.0.1:%s -> 22\n' "$PORT"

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
variable "container_name" {
  description = "Nombre del contenedor que levanta Terraform."
  type        = string
  default     = "tf-lab-ssh"
}

variable "image" {
  description = "Imagen base. Tiene que traer python3: Ansible entra por docker exec."
  type        = string
  default     = "python:3.12-slim"
}

variable "ssh_host_port" {
  description = "Puerto del host publicado hacia el 22 del contenedor."
  type        = number
}

variable "owner" {
  description = "Marca de propiedad del ejercicio, aplicada como label."
  type        = string
  default     = "08_lab_terraform_docker_ansible_ssh"
}
EOF

cat <<EOF > iac/main.tf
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
  name  = var.container_name
  image = docker_image.base.image_id

  # python:3.12-slim no tiene servicio que lo mantenga vivo: sleep infinito.
  command = ["sleep", "infinity"]

  ports {
    internal = 22
    external = var.ssh_host_port
    ip       = "127.0.0.1"
  }

  labels {
    label = "lab"
    value = var.owner
  }
}
EOF

cat <<'EOF' > iac/outputs.tf
output "container_name" {
  description = "Nombre del contenedor creado por Terraform."
  value       = docker_container.lab.name
}

output "ssh_port" {
  description = "Puerto publicado para entrar por SSH."
  value       = var.ssh_host_port
}

output "imagen" {
  description = "Imagen base utilizada."
  value       = docker_image.base.image_id
}
EOF

cat <<EOF > iac/terraform.tfvars
# Puerto detectado como libre al generar el escenario.
ssh_host_port = $PORT
EOF

cat <<'EOF' > iac/.gitignore
.terraform/
.terraform.lock.hcl
*.tfstate
*.tfstate.backup
tfplan
EOF

cat <<EOF > inventory.yml
---
# Inventario de Ansible: el target es el contenedor que acaba de crear
# Terraform. La conexión es por el docker engine (docker exec), no por red:
# por eso no hay IP ni puerto acá. El puerto recién se usa al entrar por SSH,
# después de que el playbook levante sshd.
all:
  hosts:
    contenedor:
      ansible_connection: community.docker.docker
      ansible_host: $CONTAINER_NAME
      ansible_user: root
EOF

cat <<EOF > playbook.yml
---
# Ansible instala SSH dentro del contenedor que creó Terraform.
# Corre contra el docker engine: el contenedor no tiene red expuesta todavía.
- name: Instalar y levantar SSH dentro del contenedor creado por Terraform
  hosts: contenedor
  gather_facts: true

  vars:
    ssh_user: $SSH_USER
    pubkey_path: $WORK_DIR/keys/id_ed25519.pub

  tasks:
    - name: Mostrar el sistema donde vamos a instalar
      ansible.builtin.command: cat /etc/os-release
      register: os_release
      changed_when: false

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

cat <<'EOF' > state/.gitkeep
EOF

# --- Terraform: el ciclo completo, incluido el apply ------------------------
step "terraform init / validate / plan (directorio: $WORK_DIR/iac)"
"$TF_BIN" -chdir="$WORK_DIR/iac" init -input=false >/dev/null
"$TF_BIN" -chdir="$WORK_DIR/iac" validate
"$TF_BIN" -chdir="$WORK_DIR/iac" plan -input=false -no-color -out=tfplan | tail -12

step "Estado ANTES de Ansible: el contenedor tiene que salir sin ssh"
"$TF_BIN" -chdir="$WORK_DIR/iac" apply -input=false -auto-approve -no-color tfplan | tail -8
printf '  contenedor: %s\n' "$(docker ps --filter "name=$CONTAINER_NAME" --format '{{.Names}} | {{.Image}} | {{.Status}} | {{.Ports}}')"
docker exec "$CONTAINER_NAME" bash -c 'command -v sshd >/dev/null 2>&1 && echo "  ERROR: sshd ya estaba instalado" || echo "  sshd NO instalado (correcto)"'
docker exec "$CONTAINER_NAME" bash -c '(exec 3<>/dev/tcp/127.0.0.1/22) 2>/dev/null && echo "  ERROR: el puerto 22 ya estaba abierto" || echo "  puerto 22 cerrado (correcto)"'

# --- Ansible: instala ssh desde el docker engine ----------------------------
step "ansible-playbook (1a pasada: instala openssh-server y arranca sshd)"
if ! "$ANSIBLE_VENV/bin/ansible-playbook" -i "$WORK_DIR/inventory.yml" "$WORK_DIR/playbook.yml" \
    > "$WORK_DIR/state/playbook-run1.log" 2>&1; then
  tail -30 "$WORK_DIR/state/playbook-run1.log" >&2
  die "la primera pasada de Ansible falló"
fi
grep -vE "CryptographyDeprecationWarning|from cryptography" "$WORK_DIR/state/playbook-run1.log" | tail -30
grep -Eq 'changed=[1-9]' "$WORK_DIR/state/playbook-run1.log" \
  || die "la primera pasada no informó cambios (changed >= 1)"

step "ansible-playbook (2a pasada: idempotencia, debe dar changed=0)"
if ! "$ANSIBLE_VENV/bin/ansible-playbook" -i "$WORK_DIR/inventory.yml" "$WORK_DIR/playbook.yml" \
    > "$WORK_DIR/state/playbook-run2.log" 2>&1; then
  tail -30 "$WORK_DIR/state/playbook-run2.log" >&2
  die "la segunda pasada de Ansible falló"
fi
tail -6 "$WORK_DIR/state/playbook-run2.log"
grep -Eq 'changed=0' "$WORK_DIR/state/playbook-run2.log" \
  || die "la segunda pasada no informó changed=0"

# --- Entrada por SSH --------------------------------------------------------
step "Entrar por SSH y escribir el mensaje"
printf '  fingerprint del host key del contenedor:\n'
ssh-keyscan -p "$PORT" 127.0.0.1 2>/dev/null | ssh-keygen -lf - | sed 's/^/    /'

SSH_OPTS=(-i "$WORK_DIR/keys/id_ed25519" -p "$PORT"
  -o StrictHostKeyChecking=accept-new
  -o UserKnownHostsFile="$WORK_DIR/known_hosts"
  -o PasswordAuthentication=no -o IdentitiesOnly=yes -o BatchMode=yes)

ssh "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" \
  "echo \"$MENSAJE\" | tee /tmp/mensaje; echo \"  --- quién entró: \$(whoami)@\$(hostname)\"" \
  | sed 's/^/  /'

leido="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" 'cat /tmp/mensaje' 2>/dev/null || true)"
[[ "$leido" == "$MENSAJE" ]] || die "el mensaje leído por SSH no coincide: '$leido'"
printf '  verificado desde el host: /tmp/mensaje contiene "%s"\n' "$MENSAJE"

cat <<EOF
============================================================
ESCENARIO TERRAFORM + DOCKER + ANSIBLE LISTO EN: $WORK_DIR
CONTENEDOR: $CONTAINER_NAME (127.0.0.1:$PORT -> 22)

CONSIGNA (integración Terraform -> Docker -> Ansible -> SSH):
1. Mirá $WORK_DIR/iac/main.tf: el contenedor se crea SIN ssh, sólo con
   sleep infinity y el puerto 22 publicado en 127.0.0.1:$PORT.
2. Estado y outputs:
   $TF_BIN -chdir=$WORK_DIR/iac show
   $TF_BIN -chdir=$WORK_DIR/iac output
3. Revisá $WORK_DIR/playbook.yml: Ansible entra por
   community.docker.docker (docker exec), instala openssh-server, crea el
   usuario $SSH_USER, copia la clave con ansible.posix.authorized_key y
   arranca /usr/sbin/sshd porque el contenedor no tiene systemd.
4. Entrá por SSH desde el host y escribí el mensaje:
   ssh -i $WORK_DIR/keys/id_ed25519 -p $PORT $SSH_USER@127.0.0.1 \\
     'echo "$MENSAJE" | tee /tmp/mensaje'
5. Corré el playbook de nuevo: la 2a pasada debe dar changed=0.
6. Validación estática completa:
   bash 05/soluciones/${OWNER}.answers.sh
7. Al terminar, destruí lo que creó este lab (contenedor + estado + escenario):
   bash 05/cleanup/${OWNER}.cleanup.sh
NO se tocó el cluster k3d, el stack de Gitea ni ningún contenedor ajeno.
============================================================
EOF
