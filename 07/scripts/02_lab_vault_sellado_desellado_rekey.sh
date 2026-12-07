#!/usr/bin/env bash
# ============================================================================
# LAB 02 — HashiCorp Vault: sellado, desellado, rekey y auto-unseal
# Módulo: 07_hashicorp_vault
#
# Levanta DOS Vault reales locales:
#   . core  (127.0.0.1:8200): Shamir 5/3. Es el "Vault de llaves".
#   . edge  (127.0.0.1:8210): arranca SIN configurar; el ejercicio elige el
#     mecanismo de sellado.
#
# El escenario incluye:
#   . unseal.sh  — desella el core por API con el threshold (no deja la llave
#                  en argv ni en el historial)
#   . seal.sh    — sella el core
#   . state/core-init.json — 5 unseal keys + root token (0600)
#   . config.hcl de ambos, con las diferencias documentadas
#
# El ejercicio practica: qué es la barrier, proof de que un Vault sellado no
# entrega NADA, desellado incremental, rekey (rotar las llaves) y auto-unseal
# con `seal "transit"` (que el edge configure y pruebe).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-vault-seal"
EXPECTED_WORK_DIR="/tmp/lab-infra-vault-seal"
OWNER="02_lab_vault_sellado_desellado_rekey"
VAULT_VERSION="2.2.2"
VAULT_SHA256="5700edf139113609962fe371af7d2a53de8ecb720d545dc39b43de204515d3c4"
CACHE="${TMPDIR:-/tmp}/vault-cache"
BIN_DIR="$WORK_DIR/bin"
CORE_ADDR="http://127.0.0.1:8200"
CORE_CLUSTER="http://127.0.0.1:8201"
EDGE_ADDR="http://127.0.0.1:8210"
EDGE_CLUSTER="http://127.0.0.1:8211"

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

for bin in curl unzip sha256sum python3; do
  command -v "$bin" >/dev/null 2>&1 || die "falta $bin en el PATH"
done

# --- Detener procesos previos de ESTE lab -----------------------------------
step "Detener servers previos de este lab"
for name in core edge; do
  pidfile="$WORK_DIR/$name.pid"
  [[ -f "$pidfile" ]] || continue
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
    cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
    # Sólo se mata si es un vault server con NUESTRA config.
    if [[ "$cmdline" == *"vault server"* && "$cmdline" == *"$WORK_DIR/$name.hcl"* ]]; then
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
      echo "  $name detenido (pid $pid)"
    else
      echo "  AVISO: $pidfile no corresponde a este lab; se ignora"
    fi
  fi
done

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{core/data,edge/data,logs,state,bin}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Binario ----------------------------------------------------------------
step "Preparar el binario de Vault v$VAULT_VERSION"
ZIP="vault_${VAULT_VERSION}_linux_amd64.zip"
mkdir -p "$CACHE"
if [[ -f "$CACHE/$ZIP" ]]; then
  cp -- "$CACHE/$ZIP" "$WORK_DIR/$ZIP"
else
  curl -fsSL --retry 3 -o "$WORK_DIR/$ZIP" \
    "https://releases.hashicorp.com/vault/${VAULT_VERSION}/${ZIP}" \
    || die "no se pudo descargar Vault"
  cp -- "$WORK_DIR/$ZIP" "$CACHE/$ZIP"
fi
actual="$(sha256sum "$WORK_DIR/$ZIP" | awk '{print $1}')"
[[ "$actual" == "$VAULT_SHA256" ]] || die "SHA256 no coincide ($actual)"
unzip -o -q "$WORK_DIR/$ZIP" -d "$WORK_DIR" || die "no se pudo descomprimir"
mv -f "$WORK_DIR/vault" "$BIN_DIR/vault"
chmod 0750 "$BIN_DIR/vault"
rm -f -- "$WORK_DIR/$ZIP"
printf '  %s\n' "$("$BIN_DIR/vault" version | head -1)"

# --- Configuración del core (Shamir) ---------------------------------------
step "Escribir core.hcl (Shamir, 5/3)"
cat <<'EOF' > core.hcl
# "Vault de llaves": sella con Shamir (el mecanismo por defecto).
# La master key se parte en shares; el threshold de ellas abre la barrier.
ui = false
disable_mlock = true

storage "file" {
  path = "/tmp/lab-infra-vault-seal/core/data"
}

listener "tcp" {
  address     = "127.0.0.1:8200"
  tls_disable = true
}

api_addr     = "http://127.0.0.1:8200"
# cluster_addr define el listener interno. Sin él, Vault lo deriva del puerto
# api (+1) y puede chocar con otro Vault del lab. En producción va en 8201.
cluster_addr = "http://127.0.0.1:8201"
EOF

step "Escribir edge.hcl (sin mecanismo de sellado todavía)"
cat <<'EOF' > edge.hcl
# Vault "de borde": arranca con Shamir por defecto. El ejercicio le agrega
# `seal "transit"` para que se deselle solo contra el core.
ui = false
disable_mlock = true

storage "file" {
  path = "/tmp/lab-infra-vault-seal/edge/data"
}

listener "tcp" {
  address     = "127.0.0.1:8210"
  tls_disable = true
}

api_addr     = "http://127.0.0.1:8210"
cluster_addr = "http://127.0.0.1:8211"
EOF

# --- Arrancar el core e inicializarlo ---------------------------------------
step "Arrancar e inicializar el core"

# El core escucha en 8200, el mismo puerto que el Vault del lab 01. Si ese
# lab quedó vivo (o hay otro Vault local), el puerto ya está tomado: el nuevo
# core moriría con "address already in use" pero el bucle de espera vería
# responder al Vault ajeno y seguiría, para fallar más tarde con un confuso
# "Vault is already initialized". Mejor detectarlo acá y decir qué pasa.
if curl -s -m 1 -o /dev/null "$CORE_ADDR/v1/sys/health" 2>/dev/null; then
  {
    echo "  Ya hay algo escuchando en $CORE_ADDR:"
    curl -s -m 2 "$CORE_ADDR/v1/sys/health" 2>/dev/null | sed 's/^/    /'
    echo "  Este lab necesita el puerto libre (arranca su propio Vault ahí)."
    echo "  Si es el Vault del lab 01, limpialo:"
    echo "    bash 07/cleanup/01_lab_vault_configuracion_servidor.cleanup.sh"
  } >&2
  die "el puerto 8200 ya está en uso; no se arranca el core de este lab"
fi

"$BIN_DIR/vault" server -config="$WORK_DIR/core.hcl" > "$WORK_DIR/logs/core.log" 2>&1 &
CORE_PID=$!
echo "$CORE_PID" > "$WORK_DIR/core.pid"
chmod 0640 "$WORK_DIR/core.pid"
for _ in $(seq 1 100); do
  curl -s -m 1 -o /dev/null "$CORE_ADDR/v1/sys/health" && break
  kill -0 "$CORE_PID" 2>/dev/null || break
  sleep 0.2
done
# Que responda el puerto no alcanza: tiene que responder NUESTRO proceso.
if ! kill -0 "$CORE_PID" 2>/dev/null; then
  tail -20 "$WORK_DIR/logs/core.log" | sed 's/^/  /' >&2
  die "el core no arrancó (murió el proceso $CORE_PID)"
fi
curl -s -m 1 -o /dev/null "$CORE_ADDR/v1/sys/health" || {
  tail -20 "$WORK_DIR/logs/core.log" | sed 's/^/  /' >&2
  die "el core no arrancó"; }
echo "  core arriba (pid $CORE_PID) en $CORE_ADDR"

"$BIN_DIR/vault" operator init -address="$CORE_ADDR" \
  -key-shares=5 -key-threshold=3 -format=json > "$WORK_DIR/state/core-init.json"
chmod 600 "$WORK_DIR/state/core-init.json"
echo "  core inicializado: 5 shares / threshold 3"

# --- Helpers de desellado ---------------------------------------------------
step "Instalar helpers unseal.sh / seal.sh"
cat <<'EOF' > unseal.sh
#!/usr/bin/env bash
# Desella el core aportando `threshold` llaves distintas, por API.
# Uso: ./unseal.sh            (usa las 3 primeras de state/core-init.json)
#      ./unseal.sh 0 2 4      (elige qué shares aportar)
set -euo pipefail
VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"
INIT="${INIT:-state/core-init.json}"
TMP="$(mktemp)"
trap 'rm -f -- "$TMP"' EXIT

idx=("$@")
if [[ ${#idx[@]} -eq 0 ]]; then idx=(0 1 2); fi

for i in "${idx[@]}"; do
  # La llave se extrae a un archivo temporal y se envía con --data @archivo:
  # nunca aparece en argv (ps) ni en el historial del shell.
  python3 -c 'import json,sys
key = json.load(open(sys.argv[1]))["unseal_keys_b64"][int(sys.argv[2])]
print(json.dumps({"key": key}))' "$INIT" "$i" > "$TMP"
  chmod 600 "$TMP"
  curl -s --fail -X PUT -H 'Content-Type: application/json' \
    --data @"$TMP" "$VAULT_ADDR/v1/sys/unseal" \
  | python3 -c 'import json,sys
d = json.load(sys.stdin)
print("  share %s → sealed=%s progress=%s/%s" % (sys.argv[1], d["sealed"], d.get("progress",0), d.get("n",0)))' "$i"
  rm -f -- "$TMP"
done
EOF

cat <<'EOF' > seal.sh
#!/usr/bin/env bash
# Sella el core: la barrier se cierra y NADIE puede leer secretos.
set -euo pipefail
VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"
INIT="${INIT:-state/core-init.json}"
TOKEN="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["root_token"])' "$INIT")"
curl -s --fail -X PUT -H "X-Vault-Token: $TOKEN" "$VAULT_ADDR/v1/sys/seal" -o /dev/null
echo "  core sellado."
EOF

chmod 0750 unseal.sh seal.sh

# Escribir algo para demostrar que un sellado lo vuelve inaccesible.
ROOT_TOKEN="$(python3 -c 'import json;print(json.load(open("state/core-init.json"))["root_token"])')"
bash ./unseal.sh >/dev/null
# `-address` no existe en todos los subcomandos: se usa VAULT_ADDR + VAULT_TOKEN.
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$ROOT_TOKEN" \
  "$BIN_DIR/vault" secrets enable -path=secret -version=2 kv >/dev/null 2>&1 || true
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$ROOT_TOKEN" \
  "$BIN_DIR/vault" kv put secret/demo usuario=taskflow password=secreto-de-lab >/dev/null
echo "  secreto de prueba escrito en secret/demo"

cat <<'EOF' > .gitignore
data/
logs/
state/*.json
bin/
core.hcl.tmp
edge-transit.hcl
EOF

cat <<EOF
=================================================================
LAB 02 — SELLADO Y DESELLADO LISTO EN: $WORK_DIR
CONSIGNA (barrier, Shamir, rekey y auto-unseal):
1. Entendé la barrier: sellá y comprobá que NO se puede leer nada.
   cd $WORK_DIR
   export VAULT_ADDR=$CORE_ADDR
   export VAULT_TOKEN=\$(python3 -c 'import json;print(json.load(open("state/core-init.json"))["root_token"])')
   $BIN_DIR/vault kv get secret/demo          # funciona
   ./seal.sh
   $BIN_DIR/vault kv get secret/demo          # 503: la barrier está cerrada
   curl -s -o /dev/null -w 'HTTP=%{http_code}\n' $CORE_ADDR/v1/sys/health   # 503
2. Desellá de a una llave y mirá el progreso:
   ./unseal.sh 0        # 1/3
   ./unseal.sh 0        # la MISMA llave no suma: sigue 1/3
   ./unseal.sh 1        # 2/3
   ./unseal.sh 2        # 0/3 y sealed=false
3. REKEY: rotá las llaves viejas por 5/3 nuevas (las viejas dejan de servir):
   $BIN_DIR/vault operator rekey -init -key-shares=5 -key-threshold=3 \\
     -format=json > state/rekey-init.json
   # (el ejercicio completo está en las respuestas: requiere el nonce y las
   #  llaves VIEJAS, y devuelve las NUEVAS)
4. AUTO-UNSEAL: configurá el edge para que se deselle solo contra el core.
   # a) en el core: habilitar transit y crear una key de sellado
   $BIN_DIR/vault secrets enable -path=transit transit
   $BIN_DIR/vault write -f transit/keys/autounseal
   # b) crear una política que sólo permita cifrar/descifrar con esa key
   #    (NO usar el root token en el edge: está en las respuestas)
   # c) agregar al edge.hcl:
   #    seal "transit" {
   #      address         = "$CORE_ADDR"
   #      token           = "<token de la política>"
   #      key_name        = "autounseal"
   #      mount_path      = "transit/"
   #      disable_renewal = "true"
   #    }
   # d) arrancar el edge e inicializarlo con recovery shares:
   curl -s -X PUT -H 'Content-Type: application/json' \\
     --data '{"recovery_shares":3,"recovery_threshold":2}' \\
     $EDGE_ADDR/v1/sys/init
   #    ⚠️ con auto-unseal NO hay unseal keys: hay RECOVERY keys.
   #       Y el server arranca DESELLADO (esa es toda la gracia).
   # e) reiniciar el edge: vuelve solo a sealed=false
   # f) bajar el core: el edge ya no puede arrancar (dial: connection refused)
5. Validación completa con respuestas:
   bash 07/soluciones/02_lab_vault_sellado_desellado_rekey.answers.sh
El lab SÓLO usa procesos locales en 127.0.0.1:8200/8210 y $WORK_DIR.
Cleanup (baja ambos servers y borra el escenario):
VAULT_CLEANUP_CONFIRM=taskflow-vault-seal bash 07/cleanup/02_lab_vault_sellado_desellado_rekey.cleanup.sh
=================================================================
EOF
