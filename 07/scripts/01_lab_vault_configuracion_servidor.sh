#!/usr/bin/env bash
# ============================================================================
# LAB 01 — HashiCorp Vault: configuración de un servidor real
# Módulo: 07_hashicorp_vault
#
# Levanta un Vault REAL (binario oficial, verificado por SHA256) como proceso
# local, con storage "file" y listener TCP sin TLS en 127.0.0.1:8200.
# El escenario queda listo para practicar:
#   . config.hcl comentado (storage, listener, api_addr, cluster_addr, telemetry)
#   . arranque del server y lectura de /v1/sys/health
#   . operator init (5 shares / 3 threshold) e inicio de sesión con root token
#   . habilitar el motor kv-v2, escribir/leer/versionar/borrar un secreto
#   . montar un segundo motor kv (app/) y comparar aislamiento
#
# El generador NO inicializa el Vault: deja el server corriendo SIN inicializar
# para que el ejercicio haga init/unseal y observe cada paso.
# (El lab 02 cubre sellado y desellado en profundidad.)
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-vault"
EXPECTED_WORK_DIR="/tmp/lab-infra-vault"
OWNER="01_lab_vault_configuracion_servidor"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
VAULT_VERSION="2.2.2"
VAULT_SHA256="5700edf139113609962fe371af7d2a53de8ecb720d545dc39b43de204515d3c4"
VAULT_ADDR_LOCAL="http://127.0.0.1:8200"
BIN_DIR="$WORK_DIR/bin"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2; exit 1; }
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2; exit 1; }
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2; exit 1; fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2; exit 1; }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- Toolchain --------------------------------------------------------------
step "Verificar toolchain (curl, unzip, sha256sum, python3)"
for bin in curl unzip sha256sum python3; do
  command -v "$bin" >/dev/null 2>&1 || die "falta $bin en el PATH"
done

# Si hay un Vault viejo de este lab corriendo, se detiene antes de rearmar.
step "Detener un server previo de este lab (si existe)"
if [[ -f "$WORK_DIR/server.pid" ]]; then
  old_pid="$(cat "$WORK_DIR/server.pid" 2>/dev/null || true)"
  if [[ -n "$old_pid" ]] && kill -0 "$old_pid" 2>/dev/null; then
    kill "$old_pid" 2>/dev/null || true
    for _ in $(seq 1 20); do kill -0 "$old_pid" 2>/dev/null || break; sleep 0.5; done
    echo "  server previo (pid $old_pid) detenido"
  else
    echo "  no había un server vivo de este lab"
  fi
fi

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{data,logs,state,bin}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Binario de Vault (descargado y verificado) -----------------------------
step "Preparar el binario de Vault v$VAULT_VERSION"
ZIP="vault_${VAULT_VERSION}_linux_amd64.zip"
URL="https://releases.hashicorp.com/vault/${VAULT_VERSION}/${ZIP}"
CACHE="${TMPDIR:-/tmp}/vault-cache"
mkdir -p "$CACHE" "$CACHE/keys"

if [[ -x "$BIN_DIR/vault" ]] && "$BIN_DIR/vault" version 2>/dev/null | grep -q "v$VAULT_VERSION"; then
  echo "  binario ya presente en el escenario"
else
  # Caché compartida entre corridas: se evita re-descargar 178 MB cada vez.
  if [[ -f "$CACHE/$ZIP" ]]; then
    echo "  usando la caché $CACHE/$ZIP"
    cp -- "$CACHE/$ZIP" "$WORK_DIR/$ZIP"
  else
    echo "  descargando $URL"
    curl -fsSL --retry 3 -o "$WORK_DIR/$ZIP" "$URL" || die "no se pudo descargar Vault"
    cp -- "$WORK_DIR/$ZIP" "$CACHE/$ZIP"
  fi

  # Integridad: SHA256 oficial, comprobado contra el valor fijado en el lab.
  actual="$(sha256sum "$WORK_DIR/$ZIP" | awk '{print $1}')"
  [[ "$actual" == "$VAULT_SHA256" ]] \
    || die "SHA256 no coincide (esperado $VAULT_SHA256, obtenido $actual)"
  echo "  SHA256 verificado: ${actual:0:16}..."

  unzip -o -q "$WORK_DIR/$ZIP" -d "$WORK_DIR" || die "no se pudo descomprimir Vault"
  mv -f "$WORK_DIR/vault" "$BIN_DIR/vault"
  chmod 0750 "$BIN_DIR/vault"
  rm -f -- "$WORK_DIR/$ZIP"
fi
printf '  %s\n' "$("$BIN_DIR/vault" version)"

# --- Configuración del server -----------------------------------------------
step "Escribir config.hcl"
cat <<'EOF' > config.hcl
# ============================================================================
# Configuración de un servidor Vault de laboratorio (NO producción)
# ----------------------------------------------------------------------------
# Producción exige: TLS real, storage en HA (Raft/Consul), auto-unseal (KMS/HSM)
# y `disable_mlock = false` con la capacidad IPC_LOCK disponible.
# ============================================================================

# La UI web queda apagada: este lab trabaja con la API y la CLI.
ui = false

# Necesario cuando el proceso NO tiene la capability IPC_LOCK (contenedores sin
# privilegios, como este). Con mlock activo, Vault impide que sus claves se
# paginen a swap: en producción se deja en false y se da la capability.
disable_mlock = true

# --- Almacenamiento ---------------------------------------------------------
# "file" es single-node: sirve para aprender, no para alta disponibilidad.
# En producción: storage "raft" { ... } con 3 o 5 nodos.
storage "file" {
  path = "/tmp/lab-infra-vault/data"
}

# --- Listener (API) ---------------------------------------------------------
# Sin TLS porque es 127.0.0.1 y es un lab. En producción SIEMPRE tls_disable=false
# con certificados válidos: sin TLS, el root token viaja en claro.
listener "tcp" {
  address     = "127.0.0.1:8200"
  tls_disable = true
}

# Dirección que Vault publica a los clientes (redirecciones y respuestas).
api_addr     = "http://127.0.0.1:8200"

# Dirección para el tráfico interno entre nodos (sólo con HA).
cluster_addr = "http://127.0.0.1:8201"

# --- Telemetría -------------------------------------------------------------
# Expone /v1/sys/metrics en formato Prometheus.
telemetry {
  prometheus_retention_time = "30s"
  disable_hostname          = true
}
EOF

# --- Arranque ---------------------------------------------------------------
step "Arrancar el server ($VAULT_ADDR_LOCAL)"

# Si el puerto ya está tomado, el server nuevo muere con "address already in
# use" pero el bucle de espera vería responder al Vault ajeno y seguiría,
# trabajando contra él sin darse cuenta. Se comprueba antes.
if curl -s -m 1 -o /dev/null "$VAULT_ADDR_LOCAL/v1/sys/health" 2>/dev/null; then
  {
    echo "  Ya hay algo escuchando en $VAULT_ADDR_LOCAL:"
    curl -s -m 2 "$VAULT_ADDR_LOCAL/v1/sys/health" 2>/dev/null | sed 's/^/    /'
    echo "  Este lab necesita el puerto libre (arranca su propio Vault ahí)."
    echo "  Si es el Vault de otro lab:"
    echo "    bash 07/cleanup/01_lab_vault_configuracion_servidor.cleanup.sh"
  } >&2
  die "el puerto 8200 ya está en uso; no se arranca el server de este lab"
fi

"$BIN_DIR/vault" server -config="$WORK_DIR/config.hcl" \
  > "$WORK_DIR/logs/server.log" 2>&1 &
SERVER_PID=$!
echo "$SERVER_PID" > "$WORK_DIR/server.pid"
chmod 0640 "$WORK_DIR/server.pid"

ready=0
for _ in $(seq 1 100); do
  if curl -s -m 1 -o /dev/null "$VAULT_ADDR_LOCAL/v1/sys/health"; then ready=1; break; fi
  kill -0 "$SERVER_PID" 2>/dev/null || break
  sleep 0.2
done
# Que responda el puerto no alcanza: tiene que responder NUESTRO proceso.
if [[ "$ready" == "1" ]] && ! kill -0 "$SERVER_PID" 2>/dev/null; then
  tail -20 "$WORK_DIR/logs/server.log" | sed 's/^/  /' >&2
  die "el puerto responde pero el server de este lab murió (pid $SERVER_PID)"
fi
if [[ "$ready" != "1" ]]; then
  tail -20 "$WORK_DIR/logs/server.log" | sed 's/^/  /' >&2
  die "el server no respondió en $VAULT_ADDR_LOCAL"
fi
echo "  server arriba (pid $SERVER_PID)"

# Estado inicial: sin inicializar y sellado. Esto es lo que el ejercicio cambia.
curl -s "$VAULT_ADDR_LOCAL/v1/sys/health" > "$WORK_DIR/state/health-inicial.json"
python3 - "$WORK_DIR/state/health-inicial.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
# /v1/sys/health no incluye storage_type: eso lo reporta `vault status`.
print("  initialized=%s sealed=%s standby=%s version=%s"
      % (d["initialized"], d["sealed"], d.get("standby"), d["version"]))
PY

cat <<EOF > .gitignore
data/
logs/
state/*.json
init.json
root-token
bin/
EOF

cat <<EOF
=================================================================
LAB 01 — SERVIDOR VAULT LISTO (SIN INICIALIZAR) EN: $WORK_DIR
CONSIGNA (configurar un Vault de cero):
1. Entendé la configuración y verificá el server:
   cd $WORK_DIR
   cat config.hcl
   export VAULT_ADDR=$VAULT_ADDR_LOCAL
   $BIN_DIR/vault status
2. Inicializá Vault con 5 shares y threshold 3 (guarda la salida en init.json):
   $BIN_DIR/vault operator init -key-shares=5 -key-threshold=3 -format=json \\
     > init.json && chmod 600 init.json
   # init.json contiene las 5 unseal keys y el root token: NUNCA al repo.
3. Desellá aportando 3 de las 5 llaves (por la API, para no dejarlas en el
   historial ni en 'ps'):
   for i in 0 1 2; do
     KEY=\$(python3 -c "import json;print(json.load(open('init.json'))['unseal_keys_b64'][\$i])")
     printf '{"key":"%s"}' "\$KEY" > /tmp/unseal.json
     curl -s -X PUT -H 'Content-Type: application/json' \\
       --data @/tmp/unseal.json $VAULT_ADDR_LOCAL/v1/sys/unseal | \\
       python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["sealed"],d.get("progress"))'
     rm -f /tmp/unseal.json
   done
4. Login y motores de secretos:
   export VAULT_TOKEN=\$(python3 -c "import json;print(json.load(open('init.json'))['root_token'])")
   $BIN_DIR/vault secrets list
   $BIN_DIR/vault secrets enable -path=secret -version=2 kv
   $BIN_DIR/vault secrets enable -path=app   -version=2 kv
5. Escribí, leé, versioná y borrá:
   $BIN_DIR/vault kv put secret/demo username=taskflow password=demo-pass-2026
   $BIN_DIR/vault kv get secret/demo
   $BIN_DIR/vault kv put secret/demo username=taskflow password=nueva-pass-2026
   $BIN_DIR/vault kv get -version=1 secret/demo
   $BIN_DIR/vault kv metadata get secret/demo
6. Compará aislamiento entre motores:
   $BIN_DIR/vault kv put app/config entorno=lab
   $BIN_DIR/vault kv list secret/
   $BIN_DIR/vault kv list app/
7. Validación completa con respuestas:
   bash 07/soluciones/01_lab_vault_configuracion_servidor.answers.sh
El lab SÓLO usa el proceso local y $WORK_DIR. No toca el cluster ni Docker.
Cleanup (detiene el server y borra el escenario con sus llaves):
VAULT_CLEANUP_CONFIRM=taskflow-vault bash 07/cleanup/01_lab_vault_configuracion_servidor.cleanup.sh
=================================================================
EOF
