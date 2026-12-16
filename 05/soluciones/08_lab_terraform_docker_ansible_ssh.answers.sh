#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 08 (05_iac): Terraform crea el contenedor sin ssh,
#           Ansible lo instala por el docker engine y se entra por SSH.
#
# Verifica la toolchain (Terraform + Docker + venv + colecciones), la
# estructura del escenario, que el estado de Terraform gestione exactamente
# el contenedor con el label del lab y el puerto publicado, que la primera
# pasada de Ansible haya instalado openssh-server (changed >= 1), que la
# segunda dé changed=0, y que la entrada por SSH escriba el mensaje
# "entramos desde docker" en /tmp/mensaje del contenedor.
# No destruye nada: la destrucción queda para el cleanup.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/08_lab_terraform_docker_ansible_ssh.sh"
WORK_DIR="/tmp/lab-infra-tf-docker-ssh"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-docker-ssh"
IAC="$WORK_DIR/iac"
STATE="$WORK_DIR/state"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
OWNER_LABEL="08_lab_terraform_docker_ansible_ssh"
CONTAINER_NAME="tf-lab-ssh"
SSH_USER="devops"
MENSAJE="entramos desde docker"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"
[[ ! -L "$WORK_DIR" || ! -e "$WORK_DIR" ]] || die "$WORK_DIR no puede ser un enlace simbólico"

fail=0
check() {
  local description="$1"
  shift
  if "$@"; then ok "$description"; else printf '    \033[31mFALLA:\033[0m %s\n' "$description"; fail=1; fi
}

export LC_ALL=C.UTF-8
export PYTHONWARNINGS=ignore

TF_BIN=""
for candidato in "$TOOLS_DIR/bin/terraform" "$(command -v terraform || true)" /usr/local/bin/terraform; do
  if [[ -n "$candidato" && -x "$candidato" ]] && "$candidato" version >/dev/null 2>&1; then
    TF_BIN="$candidato"
    break
  fi
done

# ---------------------------------------------------------------------------
# Paso 0 — escenario, toolchain y contenedores previos
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario y toolchain"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$IAC/main.tf" || -z "$TF_BIN" ]]; then
  warn "escenario o toolchain ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ -n "$TF_BIN" ]] || die "falta Terraform"
[[ -x "$VENV/bin/ansible-playbook" ]] || die "falta el venv de Ansible: $VENV"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
docker info >/dev/null 2>&1 || die "Docker Engine no responde"
ok "Terraform: $("$TF_BIN" version | head -1)"
ok "Ansible:   $("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1)"
ok "Docker:    $(docker version --format '{{.Server.Version}}')"

coleccion_instalada() {
  "$VENV/bin/ansible-galaxy" collection list 2>/dev/null | awk '{print $1}' | grep -Fxq "$1"
}
check "colección community.docker instalada (conexión docker)" coleccion_instalada community.docker
check "colección ansible.posix instalada (authorized_key)" coleccion_instalada ansible.posix
check "el locale no rompe ansible (LC_ALL=$LC_ALL)" "$VENV/bin/ansible-playbook" --version >/dev/null

# Guarda de aislamiento: todo contenedor que no es el del lab tiene que seguir
# exactamente igual antes y después de este script.
contenedores_ajenos() {
  docker ps -a --format '{{.Names}}|{{.Image}}|{{.Status}}' | grep -v "^${CONTAINER_NAME}|" | sort
}
AJENOS_ANTES="$(contenedores_ajenos)"

# ---------------------------------------------------------------------------
# Paso 1 — estructura del escenario
# ---------------------------------------------------------------------------
step "Paso 1 — estructura: Terraform, inventario y playbook"
check "versions.tf declara el provider kreuzwerker/docker" \
  grep -q 'kreuzwerker/docker' "$IAC/versions.tf"
check "main.tf crea docker_container" grep -q 'resource "docker_container"' "$IAC/main.tf"
check "el contenedor arranca con sleep infinity (sin servicio)" \
  grep -q 'sleep", "infinity' "$IAC/main.tf"
check "publica sólo el 22 en 127.0.0.1" \
  bash -c 'grep -q "ip       = \"127.0.0.1\"" "$1" && grep -q "internal = 22" "$1"' _ "$IAC/main.tf"
check "el contenedor lleva el label de propiedad" grep -q 'label = "lab"' "$IAC/main.tf"
check "no hay credenciales ni passwords en los .tf" \
  bash -c '! grep -RqsE "password|secret|token" "$1"/*.tf "$1"/*.tfvars' _ "$IAC"
check "el inventario usa connection docker (docker exec)" \
  grep -q 'ansible_connection: community.docker.docker' "$WORK_DIR/inventory.yml"
check "el inventario apunta al contenedor de Terraform" \
  grep -q "ansible_host: $CONTAINER_NAME" "$WORK_DIR/inventory.yml"
check "el playbook instala openssh-server" \
  grep -q 'name: openssh-server' "$WORK_DIR/playbook.yml"
check "el playbook arranca sshd a mano (no hay systemd)" \
  grep -q '/usr/sbin/sshd' "$WORK_DIR/playbook.yml"
check "el playbook copia la clave con ansible.posix.authorized_key" \
  grep -q 'ansible.posix.authorized_key' "$WORK_DIR/playbook.yml"
check "la clave privada del lab tiene permisos 600" \
  test "$(stat -c '%a' "$WORK_DIR/keys/id_ed25519")" = "600"
# Sólo se buscan claves que YO dejó este lab (por el comment del owner): puede
# haber claves personales del usuario en ~/.ssh que no son de este ejercicio.
claves_ajenas="$(find /tmp /home/devops -maxdepth 3 -name 'id_ed25519*' \
  ! -path "$WORK_DIR/*" -exec grep -ls "$OWNER_LABEL" {} + 2>/dev/null || true)"
check "el lab no dejó claves privadas fuera del escenario" test -z "$claves_ajenas"

# ---------------------------------------------------------------------------
# Paso 2 — estado de Terraform y contenedor vivo
# ---------------------------------------------------------------------------
step "Paso 2 — estado de Terraform y contenedor"
recursos="$("$TF_BIN" -chdir="$IAC" state list 2>/dev/null)"
printf '%s\n' "$recursos" | sed 's/^/    /'
check "el estado gestiona exactamente imagen y contenedor" \
  bash -c '[ "$(printf "%s\n" "$1" | grep -c .)" = "2" ]' _ "$recursos"
check "el estado registra docker_container.lab" \
  bash -c 'printf "%s\n" "$1" | grep -q "docker_container.lab"' _ "$recursos"
check "la imagen gestionada es python:3.12-slim" \
  grep -q 'python:3.12-slim' "$IAC/terraform.tfstate"

check "el contenedor existe" bash -c 'docker inspect "$0" >/dev/null' "$CONTAINER_NAME"
check "el contenedor está corriendo" \
  test "$(docker inspect -f '{{.State.Status}}' "$CONTAINER_NAME")" = "running"
check "el label lab coincide con el del ejercicio" \
  test "$(docker inspect -f '{{index .Config.Labels "lab"}}' "$CONTAINER_NAME")" = "$OWNER_LABEL"
check "la imagen del contenedor es la base del lab" \
  bash -c 'docker image inspect --format "{{.RepoTags}}" "$(docker inspect -f "{{.Image}}" "$0")" | grep -q "python:3.12-slim"' \
  "$CONTAINER_NAME"

PORT="$("$TF_BIN" -chdir="$IAC" output -raw ssh_port 2>/dev/null || true)"
[[ "$PORT" =~ ^[0-9]+$ ]] || die "no pude leer el output ssh_port"
check "el puerto publicado coincide con el output de Terraform" \
  bash -c 'docker inspect -f "{{(index .NetworkSettings.Ports \"22/tcp\" 0).HostPort}}" "$0" | grep -qx "$1"' \
  "$CONTAINER_NAME" "$PORT"
check "el bind es 127.0.0.1 y no 0.0.0.0" \
  bash -c 'docker inspect -f "{{(index .NetworkSettings.Ports \"22/tcp\" 0).HostIp}}" "$0" | grep -qx "127.0.0.1"' \
  "$CONTAINER_NAME"
check "el puerto coincide con terraform.tfvars" \
  grep -q "ssh_host_port = $PORT" "$IAC/terraform.tfvars"
ok "puerto de entrada: 127.0.0.1:$PORT -> 22"

# ---------------------------------------------------------------------------
# Paso 3 — la primera pasada de Ansible instaló SSH
# ---------------------------------------------------------------------------
step "Paso 3 — primera pasada de Ansible (instalación real)"
RUN1="$STATE/playbook-run1.log"
if [[ -f "$RUN1" ]]; then
  grep -A2 'PLAY RECAP' "$RUN1" | sed 's/^/    /'
  check "primera pasada sin failed" grep -Eq 'failed=0' "$RUN1"
  check "primera pasada con cambios reales (changed >= 1)" grep -Eq 'changed=[1-9]' "$RUN1"
  check "openssh-server se instaló con cambios" \
    bash -c 'grep -A2 "TASK \[Instalar openssh-server\]" "$1" | grep -q changed' _ "$RUN1"
  check "el usuario $SSH_USER se creó con cambios" \
    bash -c 'grep -A2 "TASK \[Crear el usuario" "$1" | grep -q changed' _ "$RUN1"
  check "sshd se arrancó con cambios" \
    bash -c 'grep -A2 "TASK \[Arrancar sshd" "$1" | grep -q changed' _ "$RUN1"
else
  warn "sin $RUN1: el escenario no se generó con este script"
  fail=1
fi

check "sshd quedó instalado dentro del contenedor" \
  bash -c 'docker exec "$0" bash -c "command -v sshd"' "$CONTAINER_NAME"
check "el usuario $SSH_USER existe dentro del contenedor" \
  bash -c 'docker exec "$0" id "$1"' "$CONTAINER_NAME" "$SSH_USER"
check "la clave pública del lab está en authorized_keys" \
  bash -c 'docker exec "$0" grep -qF "$2" "/home/$1/.ssh/authorized_keys"' \
  "$CONTAINER_NAME" "$SSH_USER" "$(cat "$WORK_DIR/keys/id_ed25519.pub")"
check "sshd responde con un banner SSH" \
  bash -c 'docker exec "$0" bash -c "exec 3<>/dev/tcp/127.0.0.1/22 && head -c 7 <&3"' "$CONTAINER_NAME"

# ---------------------------------------------------------------------------
# Paso 4 — idempotencia
# ---------------------------------------------------------------------------
step "Paso 4 — segunda pasada: idempotencia estricta"
RUN2="$STATE/playbook-run2.log"
if [[ -f "$RUN2" ]]; then
  grep -A2 'PLAY RECAP' "$RUN2" | sed 's/^/    /'
  check "segunda pasada sin failed" grep -Eq 'failed=0' "$RUN2"
  check "segunda pasada changed=0" grep -Eq 'changed=0' "$RUN2"
else
  warn "sin $RUN2: se corre el playbook para medirlo ahora"
  "$VENV/bin/ansible-playbook" -i "$WORK_DIR/inventory.yml" "$WORK_DIR/playbook.yml" \
    > "$STATE/playbook-run2.log" 2>&1 || { tail -20 "$STATE/playbook-run2.log"; die "falló el playbook"; }
  grep -A2 'PLAY RECAP' "$STATE/playbook-run2.log" | sed 's/^/    /'
  check "pasada extra sin failed" grep -Eq 'failed=0' "$STATE/playbook-run2.log"
  check "pasada extra changed=0 (idempotencia)" grep -Eq 'changed=0' "$STATE/playbook-run2.log"
fi

# ---------------------------------------------------------------------------
# Paso 5 — entrada por SSH y el mensaje
# ---------------------------------------------------------------------------
step "Paso 5 — entrada por SSH desde el host"
SSH_OPTS=(-i "$WORK_DIR/keys/id_ed25519" -p "$PORT"
  -o StrictHostKeyChecking=accept-new
  -o UserKnownHostsFile="$WORK_DIR/known_hosts"
  -o PasswordAuthentication=no -o IdentitiesOnly=yes -o BatchMode=yes)

check "el host key del contenedor tiene fingerprint" \
  bash -c 'ssh-keyscan -p "$0" 127.0.0.1 2>/dev/null | ssh-keygen -lf - | grep -q .' "$PORT"
check "la sesión SSH autentica con la clave (sin password)" \
  test "$(ssh "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" whoami 2>/dev/null || echo sin-acceso)" = "$SSH_USER"

resultado="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" \
  "echo \"$MENSAJE\" | tee /tmp/mensaje" 2>/dev/null || true)"
check "la sesión escribió el mensaje en el contenedor" \
  test "$resultado" = "$MENSAJE"

leido="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" 'cat /tmp/mensaje' 2>/dev/null || true)"
check "/tmp/mensaje contiene exactamente \"$MENSAJE\"" test "$leido" = "$MENSAJE"

dentro="$(ssh "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" 'whoami; hostname' 2>/dev/null || true)"
printf '%s\n' "$dentro" | sed 's/^/    /'
check "entró como $SSH_USER dentro del contenedor" \
  bash -c 'test "$(printf "%s\n" "$1" | head -1)" = "'"$SSH_USER"'"' _ "$dentro"

# ---------------------------------------------------------------------------
# Paso 6 — guardas de seguridad y aislamiento
# ---------------------------------------------------------------------------
step "Paso 6 — guardas de seguridad y aislamiento"
check "sin archivos de credenciales fuera de keys/" \
  bash -c '! find "$1" -maxdepth 2 \( -name "*.pem" -o -name "id_rsa*" \) | grep .' _ "$WORK_DIR"
check "el estado de Terraform no se versiona" \
  bash -c 'grep -q "*.tfstate" "$1/.gitignore" && grep -q "^tfplan$" "$1/.gitignore"' _ "$IAC"
check "el playbook no usa passwords ni become" \
  bash -c '! grep -qE "password:|become:" "$1"' _ "$WORK_DIR/playbook.yml"
check "sólo se publica 127.0.0.1 (nada de 0.0.0.0)" \
  bash -c '! grep -q "0.0.0.0" "$1"' _ "$IAC/main.tf"

AJENOS_DESPUES="$(contenedores_ajenos)"
if [[ "$AJENOS_ANTES" == "$AJENOS_DESPUES" ]]; then
  ok "ningún contenedor ajeno fue creado, modificado ni detenido"
else
  printf '    \033[31mFALLA:\033[0m cambió la lista de contenedores ajenos\n'
  diff <(printf '%s\n' "$AJENOS_ANTES") <(printf '%s\n' "$AJENOS_DESPUES") | sed 's/^/    /'
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "Terraform creó el contenedor, Ansible instaló SSH por docker y la entrada por SSH escribió el mensaje"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
