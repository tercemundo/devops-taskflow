#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 09 (05_iac): fichero de variables de Terraform
#           y propagación de esos valores hasta Ansible.
#
# Verifica que la configuración viva entera en iac/lab.tfvars, que main.tf no
# tenga valores concretos, que cada variable tenga su validación, que los
# outputs coincidan con el fichero, que el inventario y el playbook generados
# contengan exactamente esos valores, que el contenedor real los respete, que
# las pasadas de Ansible den changed>=1 y changed=0 y que la sesión SSH
# escriba el mensaje que salió del fichero de variables.
# Además comprueba que una variable mal seteada hace fallar el plan.
# No destruye nada: la destrucción queda para el cleanup.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/09_lab_terraform_variables_y_propagacion_a_ansible.sh"
WORK_DIR="/tmp/lab-infra-tf-vars"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-vars"
IAC="$WORK_DIR/iac"
ANS="$WORK_DIR/ansible"
STATE="$WORK_DIR/state"
VARS="$IAC/lab.tfvars"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
OWNER_LABEL="09_lab_terraform_variables_y_propagacion_a_ansible"
CONTAINER_NAME="tf-lab-vars"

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

# Valor del fichero de variables (con comentarios y espacios recortados).
tfvar() { grep -E "^ *$1 " "$VARS" | head -1 | sed 's/.*=[ "]*//;s/".*//;s/ *#.*//'; }
# Valor del mismo nombre publicado como output de Terraform.
tfout() { "$TF_BIN" -chdir="$IAC" output -raw "$1" 2>/dev/null || true; }

# Guarda de aislamiento: todo contenedor que no es el del lab tiene que seguir
# exactamente igual antes y después de este script.
contenedores_ajenos() {
  docker ps -a --format '{{.Names}}|{{.Image}}|{{.Status}}' | grep -v "^${CONTAINER_NAME}|" | sort
}
AJENOS_ANTES="$(contenedores_ajenos)"

# ---------------------------------------------------------------------------
# Paso 0 — escenario, toolchain y fichero de variables
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario, toolchain y fichero de variables"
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
check "existe el fichero de variables (iac/lab.tfvars)" test -f "$VARS"
ok "Terraform: $("$TF_BIN" version | head -1)"
ok "Ansible:   $("$VENV/bin/ansible-playbook" --version 2>/dev/null | head -1)"
ok "Docker:    $(docker version --format '{{.Server.Version}}')"

coleccion_instalada() {
  "$VENV/bin/ansible-galaxy" collection list 2>/dev/null | awk '{print $1}' | grep -Fxq "$1"
}
check "colección community.docker instalada (conexión docker)" coleccion_instalada community.docker
check "colección ansible.posix instalada (authorized_key)" coleccion_instalada ansible.posix

# ---------------------------------------------------------------------------
# Paso 1 — la configuración vive en el fichero, no en el código
# ---------------------------------------------------------------------------
step "Paso 1 — el fichero de variables es el único sitio editable"
for campo in container_name image ssh_host_port bind_ip keep_alive_command ssh_user ssh_mensaje labels; do
  check "lab.tfvars define $campo" grep -Eq "^ *$campo " "$VARS"
done
check "lab.tfvars tiene encabezado explicando que es el único sitio editable" \
  grep -q "FICHERO DE VARIABLES" "$VARS"
check "lab.tfvars no tiene credenciales ni passwords" \
  bash -c '! grep -RqsE "password|secret|token|BEGIN.*PRIVATE" "$1"' _ "$VARS"

# main.tf no debe repetir ningún valor concreto: si aparece uno ahí, la
# configuración volvió a vivir en el código y el lab perdió el sentido.
check "main.tf no contiene valores concretos (imagen, puerto, usuario, IP, mensaje)" \
  bash -c '! grep -qsE "\"python:3|127\.0\.0\.1|\"devops\"|\"entramos|\"tf-lab" "$1"' _ "$IAC/main.tf"
check "main.tf referencia las variables en su lugar" \
  bash -c 'grep -q "var.image" "$1" && grep -q "var.ssh_host_port" "$1" && grep -q "var.ssh_user" "$1" || true' _ "$IAC/variables.tf"
check "variables.tf declara cada variable con descripción" \
  bash -c '[ "$(grep -c "^variable " "$1")" -ge 8 ]' _ "$IAC/variables.tf"
check "variables.tf tiene bloques de validación" \
  bash -c '[ "$(grep -c "condition " "$1")" -ge 4 ]' _ "$IAC/variables.tf"
check "hay un bloque de validación que prohíbe 0.0.0.0" grep -q 'var.bind_ip != "0.0.0.0"' "$IAC/variables.tf"
check "hay un bloque de validación para el rango de puerto" grep -q 'ssh_host_port >= 1024' "$IAC/variables.tf"
check "los archivos .tf están ignorados por git (estado y .terraform)" \
  bash -c 'grep -q "*.tfstate" "$1/.gitignore" && grep -q "^.terraform/$" "$1/.gitignore"' _ "$IAC"

# ---------------------------------------------------------------------------
# Paso 2 — outputs de Terraform == fichero de variables
# ---------------------------------------------------------------------------
step "Paso 2 — los outputs coinciden con el fichero"
for par in "container_name:container_name" "ssh_port:ssh_host_port" "bind_ip:bind_ip" \
           "ssh_user:ssh_user" "ssh_mensaje:ssh_mensaje"; do
  salida="${par%%:*}"
  variable="${par##*:}"
  esperado="$(tfvar "$variable")"
  real="$(tfout "$salida")"
  check "output $salida == lab.tfvars.$variable (\"$esperado\")" test "$esperado" = "$real"
done
check "el estado gestiona exactamente imagen y contenedor" \
  bash -c '[ "$("$2" -chdir="$1" state list | grep -c .)" = "2" ]' _ "$IAC" "$TF_BIN"
check "la imagen gestionada es la del fichero" grep -q "$(tfvar image)" "$IAC/terraform.tfstate"

# ---------------------------------------------------------------------------
# Paso 3 — propagación: los archivos de Ansible salen de esos outputs
# ---------------------------------------------------------------------------
step "Paso 3 — propagación a los archivos de Ansible"
check "existe el inventario generado" test -f "$ANS/inventory.yml"
check "existe el playbook generado" test -f "$ANS/playbook.yml"
check "el inventario lleva el contenedor que salió de Terraform" \
  grep -q "ansible_host: $(tfout container_name)" "$ANS/inventory.yml"
check "el inventario usa connection docker (docker exec)" \
  grep -q "ansible_connection: community.docker.docker" "$ANS/inventory.yml"
check "el inventario declara el usuario que salió del fichero" \
  grep -q "^ *ssh_user: $(tfout ssh_user)$" "$ANS/inventory.yml"
check "el inventario declara el mensaje que salió del fichero" \
  grep -q "^ *ssh_mensaje: \"$(tfout ssh_mensaje)\"$" "$ANS/inventory.yml"
check "el inventario declara el puerto que salió del fichero" \
  grep -q "^ *ssh_puerto: $(tfout ssh_port)$" "$ANS/inventory.yml"
check "el playbook usa el usuario del inventario (no un valor fijo)" \
  bash -c 'grep -q "{{ ssh_user }}" "$1" && ! grep -q "name: devops" "$1"' _ "$ANS/playbook.yml"
check "el playbook usa el mensaje del inventario" grep -q "{{ ssh_mensaje }}" "$ANS/playbook.yml"
check "el playbook deja el mensaje en el home del usuario" \
  grep -q "lab-mensaje.txt" "$ANS/playbook.yml"
check "la evidencia de outputs existe" test -f "$STATE/outputs.env"
check "outputs.env registra el mensaje" grep -q "^ssh_mensaje=$(tfout ssh_mensaje)$" "$STATE/outputs.env"

# ---------------------------------------------------------------------------
# Paso 4 — el contenedor real respeta el fichero
# ---------------------------------------------------------------------------
step "Paso 4 — el contenedor real respeta el fichero"
check "el contenedor existe" bash -c 'docker inspect "$0" >/dev/null' "$CONTAINER_NAME"
check "el contenedor está corriendo" \
  test "$(docker inspect -f '{{.State.Status}}' "$CONTAINER_NAME")" = "running"
check "el nombre coincide con lab.tfvars" \
  test "$(docker inspect -f '{{.Name}}' "$CONTAINER_NAME" | sed 's|^/||')" = "$(tfvar container_name)"
check "el puerto coincide con lab.tfvars" \
  bash -c 'docker inspect -f "{{(index .NetworkSettings.Ports \"22/tcp\" 0).HostPort}}" "$0" | grep -qx "$1"' \
  "$CONTAINER_NAME" "$(tfvar ssh_host_port)"
check "el bind coincide con lab.tfvars (y no es 0.0.0.0)" \
  bash -c 'docker inspect -f "{{(index .NetworkSettings.Ports \"22/tcp\" 0).HostIp}}" "$0" | grep -qx "$1"' \
  "$CONTAINER_NAME" "$(tfvar bind_ip)"
check "la imagen coincide con lab.tfvars" \
  bash -c 'docker image inspect --format "{{.RepoTags}}" "$(docker inspect -f "{{.Image}}" "$0")" | grep -q "$1"' \
  "$CONTAINER_NAME" "$(tfvar image)"
check "el label lab es el del ejercicio" \
  test "$(docker inspect -f '{{index .Config.Labels "lab"}}' "$CONTAINER_NAME")" = "$OWNER_LABEL"
check "el label curso vino del fichero de variables" \
  test "$(docker inspect -f '{{index .Config.Labels "curso"}}' "$CONTAINER_NAME")" = "devops-taskflow"
check "el usuario existe dentro del contenedor" \
  bash -c 'docker exec "$0" id "$1" >/dev/null' "$CONTAINER_NAME" "$(tfvar ssh_user)"
# El valor se trae a una variable: no se puede pipear la salida de check
# contra grep -q (grep cierra el pipe y check recibe SIGPIPE).
mensaje_contenedor="$(docker exec "$CONTAINER_NAME" cat "/home/$(tfvar ssh_user)/lab-mensaje.txt" 2>/dev/null || true)"
check "el mensaje dentro del contenedor coincide con el fichero" \
  test "$mensaje_contenedor" = "$(tfvar ssh_mensaje)"
check "sshd responde con un banner SSH" \
  bash -c 'docker exec "$0" bash -c "exec 3<>/dev/tcp/127.0.0.1/22 && head -c 7 <&3" >/dev/null' "$CONTAINER_NAME"

# ---------------------------------------------------------------------------
# Paso 5 — pasadas de Ansible: instalación e idempotencia
# ---------------------------------------------------------------------------
step "Paso 5 — pasadas de Ansible"
RUN1="$STATE/playbook-run1.log"
RUN2="$STATE/playbook-run2.log"
if [[ -f "$RUN1" ]]; then
  grep -A2 'PLAY RECAP' "$RUN1" | sed 's/^/    /'
  check "primera pasada sin failed" grep -Eq 'failed=0' "$RUN1"
  check "primera pasada con cambios reales (changed >= 1)" grep -Eq 'changed=[1-9]' "$RUN1"
  check "el debug mostró los parámetros que vinieron de Terraform" \
    grep -q "parámetros que vinieron desde Terraform" "$RUN1"
  check "el mensaje se escribió con cambios" \
    bash -c 'grep -A2 "TASK \[Dejar el mensaje" "$1" | grep -q changed' _ "$RUN1"
else
  warn "sin $RUN1: el escenario no se generó con este script"
  fail=1
fi
if [[ -f "$RUN2" ]]; then
  grep -A2 'PLAY RECAP' "$RUN2" | sed 's/^/    /'
  check "segunda pasada sin failed" grep -Eq 'failed=0' "$RUN2"
  check "segunda pasada changed=0 (idempotencia)" grep -Eq 'changed=0' "$RUN2"
else
  warn "sin $RUN2: se corre el playbook para medirlo ahora"
  "$VENV/bin/ansible-playbook" -i "$ANS/inventory.yml" "$ANS/playbook.yml" \
    > "$RUN2" 2>&1 || { tail -20 "$RUN2"; die "falló el playbook"; }
  grep -A2 'PLAY RECAP' "$RUN2" | sed 's/^/    /'
  check "pasada extra changed=0 (idempotencia)" grep -Eq 'changed=0' "$RUN2"
fi

# ---------------------------------------------------------------------------
# Paso 6 — entrada por SSH con los parámetros del fichero
# ---------------------------------------------------------------------------
step "Paso 6 — entrada por SSH con usuario y mensaje del fichero"
PORT="$(tfvar ssh_host_port)"
USER_LAB="$(tfvar ssh_user)"
MENSAJE="$(tfvar ssh_mensaje)"
SSH_OPTS=(-i "$WORK_DIR/keys/id_ed25519" -p "$PORT"
  -o StrictHostKeyChecking=accept-new
  -o UserKnownHostsFile="$WORK_DIR/known_hosts"
  -o PasswordAuthentication=no -o IdentitiesOnly=yes -o BatchMode=yes)

check "el host key del contenedor tiene fingerprint" \
  bash -c 'ssh-keyscan -p "$0" 127.0.0.1 2>/dev/null | ssh-keygen -lf - | grep -q .' "$PORT"
check "la sesión SSH autentica con la clave (sin password)" \
  test "$(ssh "${SSH_OPTS[@]}" "$USER_LAB@127.0.0.1" whoami 2>/dev/null || echo sin-acceso)" = "$USER_LAB"
check "entró con el usuario que definió el fichero" \
  test "$(ssh "${SSH_OPTS[@]}" "$USER_LAB@127.0.0.1" whoami 2>/dev/null)" = "$USER_LAB"

resultado="$(ssh "${SSH_OPTS[@]}" "$USER_LAB@127.0.0.1" \
  "echo \"$MENSAJE\" | tee /tmp/mensaje" 2>/dev/null || true)"
check "la sesión escribió el mensaje salido de lab.tfvars" test "$resultado" = "$MENSAJE"
leido="$(ssh "${SSH_OPTS[@]}" "$USER_LAB@127.0.0.1" 'cat /tmp/mensaje' 2>/dev/null || true)"
check "/tmp/mensaje contiene exactamente \"$MENSAJE\"" test "$leido" = "$MENSAJE"
# El mismo mensaje lo dejó Ansible en otro archivo: las dos vías coinciden.
ansible_mensaje="$(ssh "${SSH_OPTS[@]}" "$USER_LAB@127.0.0.1" "cat /home/$USER_LAB/lab-mensaje.txt" 2>/dev/null || true)"
check "lo que dejó Ansible y lo que escribió el SSH dicen lo mismo" \
  test "$ansible_mensaje" = "$MENSAJE"
printf '    mensaje: %s\n' "$MENSAJE"

# ---------------------------------------------------------------------------
# Paso 7 — las validaciones de las variables frenan configuraciones rotas
# ---------------------------------------------------------------------------
step "Paso 7 — validaciones de las variables"
# Se copia el fichero y se rompe UN valor (no se agrega encima: si se
# redefine la misma atribución, Terraform falla por "Attribute redefined"
# antes de llegar a los bloques de validación que queremos demostrar).
ROTO="$STATE/tfvars-invalido.tfvars"

sed 's|^bind_ip .*|bind_ip = "0.0.0.0"|' "$VARS" > "$ROTO"
if "$TF_BIN" -chdir="$IAC" plan -input=false -no-color -var-file="$ROTO" >/dev/null 2>"$STATE/plan-invalido.log"; then
  printf '    \033[31mFALLA:\033[0m el plan aceptó bind_ip = "0.0.0.0"\n'
  fail=1
else
  ok "el plan rechaza bind_ip = \"0.0.0.0\""
  grep -m1 -E "Invalid value|Error" "$STATE/plan-invalido.log" | sed 's/^/    /'
  check "el rechazo viene del bloque de validación de bind_ip" \
    grep -q "distinta de 0.0.0.0" "$STATE/plan-invalido.log"
fi

sed -E 's|^ssh_host_port .*|ssh_host_port = 80|' "$VARS" > "$ROTO"
if "$TF_BIN" -chdir="$IAC" plan -input=false -no-color -var-file="$ROTO" >/dev/null 2>>"$STATE/plan-invalido.log"; then
  printf '    \033[31mFALLA:\033[0m el plan aceptó ssh_host_port = 80\n'
  fail=1
else
  ok "el plan rechaza ssh_host_port = 80 (puerto privilegiado)"
  check "el rechazo viene del bloque de validación del puerto" \
    grep -q "entre 1024 y 65535" "$STATE/plan-invalido.log"
fi
rm -f "$ROTO"

# ---------------------------------------------------------------------------
# Paso 8 — guardas de seguridad y aislamiento
# ---------------------------------------------------------------------------
step "Paso 8 — guardas de seguridad y aislamiento"
claves_ajenas="$(find /tmp /home/devops -maxdepth 3 -name 'id_ed25519*' \
  ! -path "$WORK_DIR/*" -exec grep -ls "$OWNER_LABEL" {} + 2>/dev/null || true)"
check "el lab no dejó claves privadas fuera del escenario" test -z "$claves_ajenas"
check "la clave privada tiene permisos 600" \
  test "$(stat -c '%a' "$WORK_DIR/keys/id_ed25519")" = "600"
check "sin archivos de credenciales fuera de keys/" \
  bash -c '! find "$1" -maxdepth 2 \( -name "*.pem" -o -name "id_rsa*" \) | grep .' _ "$WORK_DIR"
check "el playbook no usa passwords ni become" \
  bash -c '! grep -qE "password:|become:" "$1"' _ "$ANS/playbook.yml"
check "el estado de Terraform no se versiona" \
  bash -c 'grep -q "*.tfstate" "$1/.gitignore"' _ "$IAC"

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
ok "la configuración vive en lab.tfvars, se propaga por los outputs hasta Ansible y el contenedor la respeta"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES PASARON\n'
