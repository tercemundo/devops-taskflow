#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02 (09_hashicorp_vault): sellado, desellado,
#           rekey y auto-unseal.
#
# Verifica:
#   . la barrier: con el Vault sellado NO se entrega nada (503 / permission denied)
#   . desellado incremental por API: el progreso avanza 1/5 2/5 3/5 y abre
#   . una share repetida NO cuenta dos veces (defensa de Shamir)
#   . cualquier subconjunto del threshold desella (probado con otras shares)
#   . seal-status reporta share/ threshold correctos
#   . REKEY: se cancelan rekeys a medias, se rota 5/3 → 5/3 y las llaves
#     VIEJAS dejan de desellar; las NUEVAS sí
#   . AUTO-UNSEAL con seal "transit": el edge se inicializa con RECOVERY keys
#     (no unseal keys), arranca desellado, sobrevive un reinicio y deja de
#     arrancar si el core (proveedor de llaves) está caído
#   . el token del core usado por el edge está acotado a transit (no root)
#
# Re-ejecutable: detecta y deshace el auto-unseal previo antes de empezar.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.sh"
WORK_DIR="/tmp/lab-infra-vault-seal"
EXPECTED_WORK_DIR="/tmp/lab-infra-vault-seal"
OWNER_LABEL="02_lab_vault_sellado_desellado_rekey"
BIN="$WORK_DIR/bin/vault"
CORE_ADDR="http://127.0.0.1:8200"
EDGE_ADDR="http://127.0.0.1:8210"
INIT="$WORK_DIR/state/core-init.json"
AUTOLAB="${AUTOLAB:-1}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
core_health() { curl -s -m 2 "$CORE_ADDR/v1/sys/health" || true; }
edge_health() { curl -s -m 2 "$EDGE_ADDR/v1/sys/health" || true; }
field() { python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get(sys.argv[1]))' "$1"; }

start_core() {
  if curl -s -m 1 -o /dev/null "$CORE_ADDR/v1/sys/health"; then return 0; fi
  VAULT_ADDR="$CORE_ADDR" nohup "$BIN" server -config="$WORK_DIR/core.hcl" \
    > "$WORK_DIR/logs/core.log" 2>&1 &
  echo $! > "$WORK_DIR/core.pid"
  for _ in $(seq 1 100); do
    curl -s -m 1 -o /dev/null "$CORE_ADDR/v1/sys/health" && return 0
    sleep 0.2
  done
  return 1
}

stop_process() {  # stop_process <nombre> <archivo de config>
  local name="$1" cfg="$2" pidfile="$WORK_DIR/$1.pid"
  [[ -f "$pidfile" ]] || return 0
  local pid; pid="$(cat "$pidfile" 2>/dev/null || true)"
  [[ -n "$pid" ]] || return 0
  kill -0 "$pid" 2>/dev/null || return 0
  local cmd; cmd="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
  if [[ "$cmd" == *"vault server"* && "$cmd" == *"$cfg"* ]]; then
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  fi
}

start_edge() {
  curl -s -m 1 -o /dev/null "$EDGE_ADDR/v1/sys/health" && return 0
  nohup "$BIN" server -config="$WORK_DIR/edge.hcl" > "$WORK_DIR/logs/edge.log" 2>&1 &
  echo $! > "$WORK_DIR/edge.pid"
  for _ in $(seq 1 120); do
    curl -s -m 1 -o /dev/null "$EDGE_ADDR/v1/sys/health" && return 0
    sleep 0.25
  done
  return 1
}

# Desella por API con la share indicada (por índice del init.json actual).
# Sin --fail: si el server rechaza la llave necesitamos ver el cuerpo del error.
unseal_share() {  # unseal_share <json-init> <indice> <addr> [campo]
  local initf="$1" idx="$2" addr="$3" campo="${4:-unseal_keys_b64}"
  local tmp; tmp="$(mktemp /tmp/opencode/unseal-XXXXXX.json)"
  chmod 600 "$tmp"
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
print(json.dumps({"key": d[sys.argv[3]][int(sys.argv[2])]}))' "$initf" "$idx" "$campo" > "$tmp"
  local out
  out="$(curl -s -X PUT -H 'Content-Type: application/json' --data @"$tmp" "$addr/v1/sys/unseal" || true)"
  rm -f -- "$tmp"
  printf '%s' "$out"
}

unseal_all() {  # unseal_all <json-init> <addr> [campo]
  local initf="$1" addr="$2" campo="${3:-unseal_keys_b64}" i
  for i in 0 1 2; do unseal_share "$initf" "$i" "$addr" "$campo" >/dev/null; done
}

root_token() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["root_token"])' "$1"; }

# ---------------------------------------------------------------------------
step "Paso 0 — escenario y toolchain"
# ---------------------------------------------------------------------------
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -x "$BIN" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
for bin in curl python3; do command -v "$bin" >/dev/null 2>&1 || die "falta $bin"; done
cd "$WORK_DIR"

[[ -f "$INIT" ]] || die "falta $INIT (¿se ejecutó el init?). Mirá el paso 2 del generador."
[[ "$(stat -c %a "$INIT")" == "600" ]] || die "core-init.json no está en 0600"
ok "escenario y toolchain listos ($("$BIN" version | head -1))"

# Se limpia el auto-unseal de una corrida anterior: se baja el edge y se
# regenera edge.hcl sin la estrofa seal, para partir de Shamir.
step "Paso 0.1 — restaurar el edge a Shamir (si quedó con auto-unseal)"
stop_process edge "$WORK_DIR/edge.hcl"
if [[ -f "$WORK_DIR/state/edge-autounseal.hcl" ]]; then
  cp -f -- "$WORK_DIR/state/edge.hcl.orig" "$WORK_DIR/edge.hcl" 2>/dev/null || true
  rm -rf -- "$WORK_DIR/edge/data"/* 2>/dev/null || true
  ok "edge restaurado a Shamir y storage limpio"
else
  ok "el edge ya estaba en Shamir"
fi
rm -f -- "$WORK_DIR/state/edge-autounseal.hcl" "$WORK_DIR/state/edge.hcl.orig"
cp -f -- "$WORK_DIR/edge.hcl" "$WORK_DIR/state/edge.hcl.orig" 2>/dev/null || true

# El core debe estar vivo.
if ! start_core; then
  tail -20 "$WORK_DIR/logs/core.log" | sed 's/^/    /'; die "el core no arranca"
fi
ok "core vivo en $CORE_ADDR"

# Guarda de coherencia: init.json tiene que poder desellar ESTE storage.
# Si alguien rotó las llaves (o borró data/) sin actualizar init.json, el lab
# quedaría con llaves que no abren nada: se rehace el escenario.
init_matches_storage() {
  local tok; tok="$(root_token "$INIT")"
  curl -s -X PUT -H "X-Vault-Token: $tok" -o /dev/null "$CORE_ADDR/v1/sys/seal" || true
  unseal_all "$INIT" "$CORE_ADDR" >/dev/null 2>&1
  [[ "$(core_health | field sealed)" == "False" ]]
}
if ! init_matches_storage; then
  warn "init.json no abre el storage actual (llaves rotadas o data/ cambiado): se regenera el escenario"
  stop_process core "$WORK_DIR/core.hcl"
  stop_process edge "$WORK_DIR/edge.hcl"
  bash "$GENERATOR" >/dev/null
  cd "$WORK_DIR"
  start_core || die "el core no arranca tras regenerar"
  [[ "$(core_health | field sealed)" == "False" ]] || unseal_all "$INIT" "$CORE_ADDR" >/dev/null
fi
ok "init.json abre el storage actual (llaves coherentes)"

# ---------------------------------------------------------------------------
step "Paso 1 — la barrier: sellado no entrega NADA"
# ---------------------------------------------------------------------------
# Estado inicial: desellado (el generador lo dejó así).
h="$(core_health)"
if [[ "$(printf '%s' "$h" | field sealed)" != "False" ]]; then
  unseal_all "$INIT" "$CORE_ADDR" >/dev/null
fi
check "el core está inicializado" bash -c 'test "$1" = "True"' _ "$(printf '%s' "$(core_health)" | field initialized)"

TOK="$(root_token "$INIT")"
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" kv get -format=json secret/demo > state/kv-antes.json 2>/dev/null \
  || die "no se pudo leer secret/demo antes de sellar"
check "con el Vault desellado, el secreto se lee" \
  bash -c 'grep -q "secreto-de-lab" "$1"' _ state/kv-antes.json

# Sellar.
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" operator seal >/dev/null
sealed_state="$(core_health | field sealed)"
check "tras sellar, /v1/sys/health reporta sealed=true" test "$sealed_state" = "True"
health_code="$(curl -s -o /dev/null -w '%{http_code}' "$CORE_ADDR/v1/sys/health")"
check "el health de un Vault sellado devuelve HTTP 503" test "$health_code" = "503"

# Ni con el root token se puede leer.
set +e
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" kv get secret/demo > state/kv-sellado.out 2>state/kv-sellado.err
sellado_rc=$?
set -e
check "con el root token, leer un secreto sellado FALLA" test "$sellado_rc" -ne 0
check "el error dice que Vault está sellado" grep -qiE 'sealed|503' state/kv-sellado.err
check "el cuerpo no contiene el secreto" bash -c '! grep -q "secreto-de-lab" "$1"' _ state/kv-sellado.out
ok "lección: mientras está sellado, la master key no está en memoria y NO hay forma de leer"

# ---------------------------------------------------------------------------
step "Paso 2 — desellado incremental: el progreso avanza share por share"
# ---------------------------------------------------------------------------
p0="$(unseal_share "$INIT" 0 "$CORE_ADDR")"
check "la 1.ª share deja el progreso en 1" bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert d[\"sealed\"] is True and d[\"progress\"]==1, d" "$1"' _ "$p0"
ok "sealed=$(printf '%s' "$p0" | field sealed) progress=$(printf '%s' "$p0" | field progress)/$(printf '%s' "$p0" | field n)"

p0b="$(unseal_share "$INIT" 0 "$CORE_ADDR")"
check "la MISMA share repetida NO suma progreso" bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert d[\"progress\"]==1, d" "$1"' _ "$p0b"

p1="$(unseal_share "$INIT" 1 "$CORE_ADDR")"
check "la 2.ª share (distinta) lleva el progreso a 2" bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert d[\"sealed\"] is True and d[\"progress\"]==2, d" "$1"' _ "$p1"

p2="$(unseal_share "$INIT" 2 "$CORE_ADDR")"
check "la 3.ª share abre la barrier (sealed=false)" bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert d[\"sealed\"] is False, d" "$1"' _ "$p2"

# Y el secreto vuelve a estar disponible.
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" kv get -format=json secret/demo > state/kv-despues.json
check "desellado, el mismo secreto se vuelve a leer" \
  bash -c 'grep -q "secreto-de-lab" "$1"' _ state/kv-despues.json

# Seal-status: shares y threshold.
VAULT_ADDR="$CORE_ADDR" "$BIN" status -format=json > state/status.json 2>/dev/null || true
check "status reporta 5 shares / threshold 3" python3 - <<'PY'
import json, os
p = "state/status.json"
d = json.load(open(p)) if os.path.exists(p) else {}
assert d.get("n") == 5 and d.get("t") == 3, d
PY

# ---------------------------------------------------------------------------
step "Paso 3 — cualquier subconjunto del threshold desella"
# ---------------------------------------------------------------------------
# Se prueba otro subconjunto: shares 4 y 3 más la 1 (no las mismas de antes).
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" operator seal >/dev/null
unseal_share "$INIT" 4 "$CORE_ADDR" >/dev/null
unseal_share "$INIT" 3 "$CORE_ADDR" >/dev/null
alt="$(unseal_share "$INIT" 1 "$CORE_ADDR")"
check "las shares 4, 3 y 1 también desellan" \
  bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert d[\"sealed\"] is False, d" "$1"' _ "$alt"

# Con 2 shares no alcanza (umbral = 3).
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" operator seal >/dev/null
unseal_share "$INIT" 0 "$CORE_ADDR" >/dev/null
only2="$(unseal_share "$INIT" 1 "$CORE_ADDR")"
check "con sólo 2 shares sigue sellado (threshold=3)" \
  bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert d[\"sealed\"] is True, d" "$1"' _ "$only2"
unseal_all "$INIT" "$CORE_ADDR" >/dev/null
ok "umbral de 3 respetado (más shares no aceleran, menos no alcanzan)"

# ---------------------------------------------------------------------------
step "Paso 4 — REKEY: rotar las llaves (las viejas dejan de servir)"
# ---------------------------------------------------------------------------
# Cuántas shares hay ahora (tras rotaciones previas puede haber cambiado).
VAULT_ADDR="$CORE_ADDR" "$BIN" status -format=json > state/status-pre.json 2>/dev/null || true
shares_prev="$(state_field() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("n"))' "$1"; }; state_field state/status-pre.json)"
threshold_prev="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("t"))' state/status-pre.json)"
ok "estado antes del rekey: $shares_prev shares / threshold $threshold_prev"

# Copia de las llaves viejas (para probar que después NO sirven).
cp -f -- "$INIT" state/core-init-viejas.json
chmod 600 state/core-init-viejas.json

# Cancelar cualquier rekey pendiente (el nonce va en el BODY del DELETE).
pend="$(curl -s -H "X-Vault-Token: $TOK" "$CORE_ADDR/v1/sys/rekey/init")"
pend_nonce="$(printf '%s' "$pend" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get("nonce") or "")')"
if [[ "$pend_nonce" == "" ]] && [[ "$(printf '%s' "$pend" | field started)" == "True" ]]; then
  die "hay un rekey en curso sin nonce legible; corré el cleanup y reintentá"
fi
if [[ -n "$pend_nonce" ]]; then
  python3 -c 'import json,sys;print(json.dumps({"nonce":sys.argv[1]}))' "$pend_nonce" > state/cancel.json
  curl -s -X DELETE -H "X-Vault-Token: $TOK" -H 'Content-Type: application/json' \
    --data @state/cancel.json "$CORE_ADDR/v1/sys/rekey/init" -o /dev/null
  rm -f -- state/cancel.json
  warn "se canceló un rekey pendiente de una corrida anterior"
fi

# Rekey a 5 shares / 3 threshold (estable para re-ejecutar el lab).
curl -s -X PUT -H "X-Vault-Token: $TOK" -H 'Content-Type: application/json' \
  --data '{"secret_shares":5,"secret_threshold":3}' \
  "$CORE_ADDR/v1/sys/rekey/init" > state/rekey-init.json
rekey_nonce="$(python3 -c 'import json,sys;print(json.load(open("state/rekey-init.json"))["nonce"])')"
req_old="$(python3 -c 'import json;print(json.load(open("state/rekey-init.json"))["required"])')"
check "el rekey pide las llaves VIEJAS (threshold actual)" test "$req_old" = "$threshold_prev"

rekey_step() {  # paso con una share VIEJA
  local idx="$1" tmp out
  tmp="$(mktemp /tmp/opencode/rekey-XXXXXX.json)"; chmod 600 "$tmp"
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
print(json.dumps({"key": d["unseal_keys_b64"][int(sys.argv[2])], "nonce": sys.argv[3]}))' \
    state/core-init-viejas.json "$idx" "$rekey_nonce" > "$tmp"
  out="$(curl -s -X PUT -H "X-Vault-Token: $TOK" -H 'Content-Type: application/json' \
    --data @"$tmp" "$CORE_ADDR/v1/sys/rekey/update")"
  rm -f -- "$tmp"
  printf '%s' "$out"
}

r1="$(rekey_step 0)"
check "el primer paso del rekey no completa" \
  bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert not d.get(\"complete\"), d" "$1"' _ "$r1"

# Hacen falta `required` llaves VIEJAS (el threshold actual), no dos: se
# aportan las que pida el server y se conserva la última respuesta.
rlast="$r1"
for ((i = 1; i < req_old; i++)); do
  rlast="$(rekey_step "$i")"
done
complete="$(printf '%s' "$rlast" | field complete)"
check "aportando el threshold de llaves viejas, el rekey completa" test "$complete" = "True"
check "el rekey devuelve 5 shares NUEVAS" \
  bash -c 'python3 -c "import json,sys;d=json.loads(sys.argv[1]);assert len(d[\"keys_base64\"])==5, d.keys()" "$1"' _ "$rlast"

# Se guarda el init rotado (llaves nuevas + el mismo root token).
python3 - "$INIT" "$rlast" <<'PY'
import json, sys, os
init_path, raw = sys.argv[1], sys.argv[2]
nuevas = json.loads(raw)
actual = json.load(open(init_path))
actual["unseal_keys_b64"] = nuevas["keys_base64"]
actual["unseal_keys_hex"] = nuevas["keys"]
json.dump(actual, open(init_path, "w"), indent=2)
os.chmod(init_path, 0o600)
PY
ok "init.json actualizado con las 5 llaves nuevas (root token se conserva)"

# Las llaves VIEJAS ya no desellan. OJO: una llave vieja NO se rechaza al
# instante — el server la acepta y recién al llegar al threshold descubre que
# no descifra la master key, y responde 400 "message authentication failed".
# Ese intento fallido además RESETEA el progreso a 0 (por eso hay que gastar el
# intento completo antes de probar las llaves nuevas).
VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK" "$BIN" operator seal >/dev/null
old_err=""
for i in 0 1 2; do
  tmp="$(mktemp /tmp/opencode/oldkey-XXXXXX.json)"; chmod 600 "$tmp"
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
print(json.dumps({"key": d["unseal_keys_b64"][int(sys.argv[2])]}))' \
    state/core-init-viejas.json "$i" > "$tmp"
  old_err="$(curl -s -X PUT -H 'Content-Type: application/json' \
    --data @"$tmp" "$CORE_ADDR/v1/sys/unseal")"
  rm -f -- "$tmp"
done
check "el threshold de llaves VIEJAS falla con auth failure" \
  grep -q 'message authentication failed' <<<"$old_err"
check "tras el intento viejo el core sigue sellado" \
  test "$(curl -s "$CORE_ADDR/v1/sys/health" | field sealed)" = "True"
check "el intento fallido resetea el progreso de desellado a 0" \
  bash -c 'test "$(curl -s "$1/v1/sys/seal-status" | python3 -c "import json,sys;print(json.load(sys.stdin).get(\"progress\") or 0)")" = "0"' _ "$CORE_ADDR"

unseal_all "$INIT" "$CORE_ADDR" >/dev/null
check "las llaves NUEVAS desellan el core" \
  test "$(curl -s "$CORE_ADDR/v1/sys/health" | field sealed)" = "False"

VAULT_ADDR="$CORE_ADDR" "$BIN" status -format=json > state/status-post.json 2>/dev/null || true
check "tras el rekey sigue habiendo 5 shares / threshold 3" python3 - <<'PY'
import json
d = json.load(open("state/status-post.json"))
assert d.get("n") == 5 and d.get("t") == 3, d
PY
rm -f -- state/core-init-viejas.json

# ---------------------------------------------------------------------------
step "Paso 5 — auto-unseal con seal \"transit\""
# ---------------------------------------------------------------------------
if [[ "$AUTOLAB" != "1" ]]; then
  warn "AUTOLAB=0: se omite la parte de auto-unseal"
else
  export VAULT_ADDR="$CORE_ADDR" VAULT_TOKEN="$TOK"

  # a) transit en el core + key de sellado.
  if ! "$BIN" secrets list -format=json 2>/dev/null | grep -q '"transit/"'; then
    "$BIN" secrets enable -path=transit transit >/dev/null
    ok "transit habilitado en el core"
  else
    ok "transit ya estaba habilitado en el core"
  fi
  "$BIN" write -f transit/keys/autounseal >/dev/null
  ok "clave transit/keys/autounseal presente"

  # b) Política mínima: sólo encrypt/decrypt con ESA key. Nunca el root token.
  cat > state/politica-autounseal.hcl <<'EOF'
# Lo mínimo para que un Vault se deselle solo contra otro:
# sólo puede usar la clave de sellado, no leer ni escribir secretos.
path "transit/encrypt/autounseal" {
  capabilities = ["update"]
}
path "transit/decrypt/autounseal" {
  capabilities = ["update"]
}
path "sys/license/status" {
  capabilities = ["read"]
}
EOF
  python3 -c 'import json,sys
print(json.dumps({"policy": open(sys.argv[1]).read()}))' state/politica-autounseal.hcl > state/politica.json
  curl -s -X PUT -H "X-Vault-Token: $TOK" -H 'Content-Type: application/json' \
    --data @state/politica.json "$CORE_ADDR/v1/sys/policies/acl/autounseal" -o /dev/null
  rm -f -- state/politica.json

  curl -s -X POST -H "X-Vault-Token: $TOK" -H 'Content-Type: application/json' \
    --data '{"policies":["autounseal"],"ttl":"24h","no_parent":true}' \
    "$CORE_ADDR/v1/auth/token/create" > state/autounseal-token.json
  chmod 600 state/autounseal-token.json
  AUTOTOK="$(python3 -c 'import json;print(json.load(open("state/autounseal-token.json"))["auth"]["client_token"])')"

  corr="$(curl -s -X POST -H "X-Vault-Token: $AUTOTOK" -H 'Content-Type: application/json' \
    --data '{"plaintext":"dGVzdA=="}' "$CORE_ADDR/v1/transit/encrypt/autounseal" -o /dev/null -w '%{http_code}')"
  check "el token de auto-unseal puede cifrar con su key" test "$corr" = "200"
  nocorr="$(curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $AUTOTOK" \
    "$CORE_ADDR/v1/secret/data/demo")"
  check "el mismo token NO puede leer secretos (no es root)" test "$nocorr" = "403"

  # c) edge.hcl con seal transit.
  cp -f -- "$WORK_DIR/edge.hcl" "$WORK_DIR/state/edge.hcl.orig"
  cp -f -- "$WORK_DIR/edge.hcl" "$WORK_DIR/state/edge-autounseal.hcl"
  python3 - "$WORK_DIR/state/edge-autounseal.hcl" "$CORE_ADDR" "$AUTOTOK" <<'PY'
import sys
path, addr, tok = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path).read()                       # leer antes de escribir
bloque = f'''
# --- Auto-unseal ------------------------------------------------------------
# El edge NO guarda llaves Shamir: pide al core que descifre su master key.
seal "transit" {{
  address         = "{addr}"
  token           = "{tok}"
  key_name        = "autounseal"
  mount_path      = "transit/"
  disable_renewal = "true"
}}
'''
open(path, "w").write(text + bloque)
PY
  chmod 600 "$WORK_DIR/state/edge-autounseal.hcl"
  cp -f -- "$WORK_DIR/state/edge-autounseal.hcl" "$WORK_DIR/edge.hcl"
  chmod 600 "$WORK_DIR/edge.hcl"
  ok "edge.hcl con seal transit (token de política acotada, nunca root)"

  # d) arrancar e inicializar el edge con RECOVERY shares.
  stop_process edge "$WORK_DIR/state/edge-autounseal.hcl"
  rm -rf -- "$WORK_DIR/edge/data"/* 2>/dev/null || true
  if ! start_edge; then
    tail -15 "$WORK_DIR/logs/edge.log" | sed 's/^/    /'
    die "el edge no arrancó con auto-unseal"
  fi
  ok "edge arriba con seal transit"

  edge_pre="$(edge_health)"
  check "el edge arranca sin inicializar" test "$(printf '%s' "$edge_pre" | field initialized)" = "False"
  seal_type="$(curl -s "$EDGE_ADDR/v1/sys/seal-status" | field type)"
  check "el edge reporta seal type transit" test "$seal_type" = "transit"

  # Con auto-unseal NO se puede pedir secret_shares: hay recovery_shares.
  bad_code="$(curl -s -o state/edge-init-bad.json -w '%{http_code}' -X PUT \
    -H 'Content-Type: application/json' \
    --data '{"secret_shares":1,"secret_threshold":1}' "$EDGE_ADDR/v1/sys/init")"
  check "el init con secret_shares es rechazado por el tipo de sellado" test "$bad_code" = "400"
  check "el error explica que secret_shares no aplica a transit" \
    grep -q 'not applicable to seal type transit' state/edge-init-bad.json

  curl -s -X PUT -H 'Content-Type: application/json' \
    --data '{"recovery_shares":3,"recovery_threshold":2}' \
    "$EDGE_ADDR/v1/sys/init" > state/edge-init.json
  chmod 600 state/edge-init.json
  edge_init_ok() {
    python3 - <<'PY'
import json
d = json.load(open("state/edge-init.json"))
assert len(d.get("recovery_keys") or []) == 3, list(d.keys())
assert len(d.get("recovery_keys_base64") or []) == 3
# La API devuelve `keys` y `keys_base64` como LISTAS VACÍAS con auto-unseal:
# no existen unseal keys que repartir (las custodia el proveedor de sellado).
assert not d.get("keys"), d.get("keys")
assert not d.get("keys_base64"), d.get("keys_base64")
assert len(d["root_token"]) >= 20
PY
  }
  check "el init del edge devuelve 3 RECOVERY keys y ningún unseal key" edge_init_ok

  edge_post="$(edge_health)"
  check "tras init, el edge queda DESELLADO sin aportar llaves" \
    test "$(printf '%s' "$edge_post" | field sealed)" = "False"

  ETOK="$(python3 -c 'import json;print(json.load(open("state/edge-init.json"))["root_token"])')"
  VAULT_ADDR="$EDGE_ADDR" VAULT_TOKEN="$ETOK" "$BIN" secrets enable -path=secret -version=2 kv >/dev/null
  VAULT_ADDR="$EDGE_ADDR" VAULT_TOKEN="$ETOK" \
    "$BIN" kv put secret/auto valor=sobrevive-al-reinicio >/dev/null
  ok "secreto escrito en el edge"

  # e) reiniciar el edge: debe volver desellado solo.
  stop_process edge "$WORK_DIR/edge.hcl"
  if ! start_edge; then die "el edge no volvió a arrancar"; fi
  restarted="$(edge_health | field sealed)"
  check "tras reiniciar, el edge se desella solo" test "$restarted" = "False"
  val="$(VAULT_ADDR="$EDGE_ADDR" VAULT_TOKEN="$ETOK" "$BIN" kv get -format=json secret/auto 2>/dev/null \
    | python3 -c 'import json,sys;print(json.load(sys.stdin)["data"]["data"]["valor"])' 2>/dev/null || echo '')"
  check "el secreto del edge sobrevive al reinicio" test "$val" = "sobrevive-al-reinicio"

  # f) si el core (proveedor de llaves) está caído, el edge no arranca.
  stop_process core "$WORK_DIR/core.hcl"
  stop_process edge "$WORK_DIR/edge.hcl"
  sleep 2
  nohup "$BIN" server -config="$WORK_DIR/edge.hcl" > "$WORK_DIR/logs/edge-sin-core.log" 2>&1 &
  echo $! > "$WORK_DIR/edge.pid"
  sleep 8
  alive=0
  curl -s -m 1 -o /dev/null "$EDGE_ADDR/v1/sys/health" && alive=1
  check "sin el core, el edge no logra arrancar" test "$alive" -eq 0
  check "el log muestra que no pudo contactar al proveedor de sellado" \
    grep -qiE 'connection refused|seal configuration|failed to' "$WORK_DIR/logs/edge-sin-core.log"

  # Restaurar: el escenario tiene que quedar usable y en Shamir.
  stop_process edge "$WORK_DIR/edge.hcl"
  rm -rf -- "$WORK_DIR/edge/data"/* 2>/dev/null || true
  cp -f -- "$WORK_DIR/state/edge.hcl.orig" "$WORK_DIR/edge.hcl"
  chmod 600 "$WORK_DIR/edge.hcl"
  rm -f -- "$WORK_DIR/state/edge-autounseal.hcl" "$WORK_DIR/state/edge.hcl.orig"
  start_core && ok "core levantado de nuevo" || warn "no se pudo levantar el core"
  if [[ "$(core_health | field sealed)" == "True" ]]; then
    unseal_all "$INIT" "$CORE_ADDR" >/dev/null
    ok "core desellado con las llaves vigentes"
  fi
  rm -f -- state/autounseal-token.json
fi

# ---------------------------------------------------------------------------
step "Paso 6 — guardas de seguridad"
# ---------------------------------------------------------------------------
tok_root="$(root_token "$INIT")"
leaked=0
if grep -rqs --exclude="core-init.json" -- "$tok_root" "$WORK_DIR" 2>/dev/null; then leaked=1; fi
check "el root token no está fuera de core-init.json" test "$leaked" -eq 0
check "el init está en 0600" bash -c 'test "$(stat -c %a "$1")" = "600"' _ "$INIT"
check "el escenario ignora data/ y logs/" \
  bash -c 'grep -qx "data/" "$1" || grep -q "^data/" "$1"' _ .gitignore

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "barrier, desellado incremental, rekey y auto-unseal verificados"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
