#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01 (09_hashicorp_vault): configuración del server
#
# Verifica el ciclo completo de configuración de un Vault real:
#   . config.hcl con storage file, listener TCP, api_addr, cluster_addr, telemetry
#   . server vivo y respuesta correcta de /v1/sys/health (sellado, sin init)
#   . operator init 5/3 y guarda de llaves con permisos 0600
#   . desellado por API aportando exactamente el threshold
#   . root token: login y consulta de sí mismo
#   . motores kv-v2 (secret/ y app/) aislados entre sí
#   . versionado de secretos, lectura de versión vieja y metadata
#   . borrado de versión vs borrado de metadata (delete vs destroy)
#   . /v1/sys/metrics expuesto por telemetry
#   . el root token y las unseal keys NO están en claro en archivos versionables
#
# Es re-ejecutable: si el escenario ya está inicializado, detecta el estado y
# reutiliza init.json (nunca re-inicializa un Vault ya inicializado).
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/09_hashicorp_vault/01_lab_vault_configuracion_servidor.sh"
WORK_DIR="/tmp/lab-infra-vault"
EXPECTED_WORK_DIR="/tmp/lab-infra-vault"
OWNER_LABEL="01_lab_vault_configuracion_servidor"
VAULT_ADDR_LOCAL="http://127.0.0.1:8200"
INIT_JSON="$WORK_DIR/init.json"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

export VAULT_ADDR="$VAULT_ADDR_LOCAL"
VAULT_BIN="$WORK_DIR/bin/vault"

# ---------------------------------------------------------------------------
step "Paso 0 — escenario y toolchain"
# ---------------------------------------------------------------------------
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -x "$VAULT_BIN" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
for bin in curl python3; do command -v "$bin" >/dev/null 2>&1 || die "falta $bin"; done
cd "$WORK_DIR"
ok "escenario y toolchain listos ($("$VAULT_BIN" version | head -1))"

# El server debe estar vivo (si el cleanup lo mató, el generador no lo rearma:
# se levanta de nuevo respetando el escenario existente).
if ! curl -s -m 2 -o /dev/null "$VAULT_ADDR_LOCAL/v1/sys/health"; then
  warn "el server no responde: se levanta con la config del escenario"
  "$VAULT_BIN" server -config="$WORK_DIR/config.hcl" \
    > "$WORK_DIR/logs/server.log" 2>&1 &
  echo $! > "$WORK_DIR/server.pid"
  for _ in $(seq 1 100); do
    curl -s -m 1 -o /dev/null "$VAULT_ADDR_LOCAL/v1/sys/health" && break
    sleep 0.2
  done
fi
curl -s -m 2 -o /dev/null "$VAULT_ADDR_LOCAL/v1/sys/health" || die "el server no responde"

# ---------------------------------------------------------------------------
step "Paso 1 — config.hcl describe un server completo"
# ---------------------------------------------------------------------------
check "declara storage file"            grep -q '^storage "file"' config.hcl
check "declara un listener TCP"         grep -q '^listener "tcp"' config.hcl
check "define api_addr"                 grep -q '^api_addr' config.hcl
check "define cluster_addr"             grep -q '^cluster_addr' config.hcl
check "habilita telemetría Prometheus"  grep -q 'prometheus_retention_time' config.hcl
check "el listener escucha en loopback" grep -q '127.0.0.1:8200' config.hcl
check "tls_disable está explicado como riesgo de lab" \
  bash -c 'grep -q "NO producción" "$1" && grep -q "tls_disable = true" "$1"' _ config.hcl

# El health debe responder y describir el estado real.
curl -s "$VAULT_ADDR_LOCAL/v1/sys/health" > state/health-check.json
health_ok() {
  python3 - "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert "initialized" in d and "sealed" in d, d
assert d["version"].startswith("2."), d["version"]
PY
}
check "el server responde /v1/sys/health con estado y versión" health_ok state/health-check.json

# ---------------------------------------------------------------------------
step "Paso 2 — operator init 5/3"
# ---------------------------------------------------------------------------
initialized="$(python3 -c 'import json;print(json.load(open("state/health-check.json"))["initialized"])')"

if [[ "$initialized" == "True" ]]; then
  warn "el Vault YA estaba inicializado: se reutiliza $INIT_JSON"
  if [[ ! -f "$INIT_JSON" ]]; then
    die "el Vault está inicializado pero falta init.json: no se puede continuar.
    Corré el cleanup (VAULT_CLEANUP_CONFIRM=taskflow-vault) y volvé a empezar."
  fi
else
  "$VAULT_BIN" operator init -key-shares=5 -key-threshold=3 -format=json > "$INIT_JSON"
  chmod 600 "$INIT_JSON"
  ok "Vault inicializado con 5 shares y threshold 3"
fi

init_shape() {
  python3 - "$INIT_JSON" <<'PY'
import json, sys, os
d = json.load(open(sys.argv[1]))
assert len(d["unseal_keys_b64"]) == 5, len(d["unseal_keys_b64"])
assert len(d["unseal_keys_hex"]) == 5, len(d["unseal_keys_hex"])
assert os.stat(sys.argv[1]).st_mode & 0o077 == 0, oct(os.stat(sys.argv[1]).st_mode)
assert len(d["root_token"]) >= 20, len(d["root_token"])
PY
}
check "init.json tiene 5 unseal keys y el root token" init_shape
check "init.json no es legible por otros (0600)" \
  bash -c 'test "$(stat -c %a "$1")" = "600"' _ "$INIT_JSON"
check "init.json está ignorado por git" grep -Fxq 'init.json' .gitignore

# ---------------------------------------------------------------------------
step "Paso 3 — desellado por API con el threshold exacto"
# ---------------------------------------------------------------------------
sealed="$(curl -s "$VAULT_ADDR_LOCAL/v1/sys/health" | python3 -c 'import json,sys;print(json.load(sys.stdin)["sealed"])')"

if [[ "$sealed" == "True" ]]; then
  unseal_with_key() {
    python3 -c 'import json,sys;print(json.dumps({"key":sys.argv[1]}))' "$1" > state/unseal-req.json
    curl -s -X PUT -H 'Content-Type: application/json' --data @state/unseal-req.json \
      "$VAULT_ADDR_LOCAL/v1/sys/unseal" > state/unseal-res.json
    rm -f state/unseal-req.json
    python3 -c 'import json,sys;d=json.load(open("state/unseal-res.json"));print("        sealed=%s progress=%s/%s" % (d["sealed"], d.get("progress",0), d.get("n",0)))'
  }

  k0="$(python3 -c 'import json;print(json.load(open("init.json"))["unseal_keys_b64"][0])')"
  k1="$(python3 -c 'import json;print(json.load(open("init.json"))["unseal_keys_b64"][1])')"
  k2="$(python3 -c 'import json;print(json.load(open("init.json"))["unseal_keys_b64"][2])')"

  unseal_with_key "$k0"
  # Aportar DOS veces la misma llave NO suma progreso: Shamir descarta duplicados.
  unseal_with_key "$k0" || true
  unseal_with_key "$k1"
  unseal_with_key "$k2"

  sealed="$(curl -s "$VAULT_ADDR_LOCAL/v1/sys/health" | python3 -c 'import json,sys;print(json.load(sys.stdin)["sealed"])')"
  check "tres llaves distintas desellaron el server" test "$sealed" = "False"
else
  ok "el server ya estaba desellado"
fi

status_shares() {
  python3 - "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["n"] == 5, d["n"]
assert d["t"] == 3, d["t"]
PY
}
status_out="$("$VAULT_BIN" status -format=json 2>/dev/null || true)"
printf '%s' "$status_out" > state/vault-status.json
check "status reporta 5 shares y threshold 3" status_shares state/vault-status.json

# ---------------------------------------------------------------------------
step "Paso 4 — root token y motores de secretos"
# ---------------------------------------------------------------------------
export VAULT_TOKEN="$(python3 -c 'import json;print(json.load(open("init.json"))["root_token"])')"

token_ok() {
  # OJO: `vault token lookup` imprime el token COMPLETO en el campo "id".
  # Se consulta sólo lo necesario y se filtra el id antes de escribir el archivo.
  "$VAULT_BIN" token lookup -format=json 2>/dev/null \
    | python3 -c '
import json, sys
d = json.load(sys.stdin)["data"]
d.pop("id", None)          # nunca al disco
d.pop("accessor", None)
print(json.dumps(d))' > state/token.json
  python3 - <<'PY'
import json
d = json.load(open("state/token.json"))
assert d["display_name"] == "root", d["display_name"]
assert d["policies"] == ["root"] or "root" in d["policies"], d["policies"]
PY
}
check "el root token se autentica y tiene la política root" token_ok

# Los motores: kv-v2 en dos paths distintos.
if ! "$VAULT_BIN" secrets list -format=json 2>/dev/null \
     | python3 -c 'import json,sys; sys.exit(0 if "secret/" in json.load(sys.stdin) else 1)'; then
  "$VAULT_BIN" secrets enable -path=secret -version=2 kv >/dev/null
fi
if ! "$VAULT_BIN" secrets list -format=json 2>/dev/null \
     | python3 -c 'import json,sys; sys.exit(0 if "app/" in json.load(sys.stdin) else 1)'; then
  "$VAULT_BIN" secrets enable -path=app -version=2 kv >/dev/null
fi
"$VAULT_BIN" secrets list -format=json > state/mounts.json
mounts_ok() {
  python3 - <<'PY'
import json
m = json.load(open("state/mounts.json"))
for path in ("secret/", "app/"):
    assert path in m, path
    assert m[path]["type"] == "kv", (path, m[path]["type"])
    assert m[path]["options"] == {"version": "2"}, (path, m[path]["options"])
# El sistema de identidad y el cubbyhole siempre están presentes.
assert "cubbyhole/" in m and "identity/" in m
PY
}
check "secret/ y app/ son motores kv-v2" mounts_ok
check "cada motor tiene su propio accessor" \
  bash -c 'python3 -c "import json;m=json.load(open(\"state/mounts.json\"));assert m[\"secret/\"][\"accessor\"]!=m[\"app/\"][\"accessor\"]"'

# ---------------------------------------------------------------------------
step "Paso 5 — escribir, versionar y leer versiones viejas"
# ---------------------------------------------------------------------------
# Se resetea el secreto (borra metadata e historial) para que el lab sea
# re-ejecutable: las versiones siempre son 1 y 2, no 5 y 6.
"$VAULT_BIN" kv metadata delete secret/demo >/dev/null 2>&1 || true
"$VAULT_BIN" kv metadata delete app/config >/dev/null 2>&1 || true

"$VAULT_BIN" kv put secret/demo username=taskflow password=demo-pass-2026 >/dev/null
"$VAULT_BIN" kv put secret/demo username=taskflow password=nueva-pass-2026 >/dev/null

"$VAULT_BIN" kv get -format=json secret/demo > state/kv-latest.json
kv_latest() {
  python3 - <<'PY'
import json
d = json.load(open("state/kv-latest.json"))["data"]
assert d["data"]["password"] == "nueva-pass-2026", d["data"]
assert d["data"]["username"] == "taskflow", d["data"]
assert d["metadata"]["version"] == 2, d["metadata"]["version"]
PY
}
check "la lectura devuelve la versión 2 (la última)" kv_latest

"$VAULT_BIN" kv get -format=json -version=1 secret/demo > state/kv-v1.json
kv_v1() {
  python3 - <<'PY'
import json
d = json.load(open("state/kv-v1.json"))["data"]
assert d["data"]["password"] == "demo-pass-2026", d["data"]
assert d["metadata"]["version"] == 1, d["metadata"]["version"]
PY
}
check "se puede leer la versión 1 (histórico intacto)" kv_v1

# kv-v2 NO guarda el valor en la ruta raíz: guarda metadata.
check "el path de metadata es distinto del de datos" \
  bash -c '"$1" kv metadata get -format=json secret/demo 2>/dev/null | python3 -c "import json,sys;d=json.load(sys.stdin);assert d[\"data\"][\"versions\"]"' _ "$VAULT_BIN"

# ---------------------------------------------------------------------------
step "Paso 6 — aislamiento entre motores y borrado de versiones"
# ---------------------------------------------------------------------------
"$VAULT_BIN" kv put app/config entorno=lab password=app-pass-2026 >/dev/null
"$VAULT_BIN" kv list -format=json secret/ > state/list-secret.json
"$VAULT_BIN" kv list -format=json app/ > state/list-app.json
listado_ok() {
  python3 - "$1" "$2" <<'PY'
import json, sys
s = set(json.load(open(sys.argv[1])))
a = set(json.load(open(sys.argv[2])))
assert "demo" in s and "config" not in s, s
assert "config" in a and "demo" not in a, a
PY
}
check "secret/ y app/ no se ven entre sí" listado_ok state/list-secret.json state/list-app.json

# Borrar la versión (soft delete): el dato deja de servirse, pero la metadata
# lo conserva marcado con deletion_time (y `destroyed: false`).
"$VAULT_BIN" kv delete -versions=2 secret/demo >/dev/null
"$VAULT_BIN" kv get -format=json secret/demo > state/kv-after-delete.json 2>/dev/null || true
soft_delete_ok() {
  python3 - <<'PY'
import json
d = json.load(open("state/kv-after-delete.json"))["data"]
assert d["metadata"]["version"] == 2, d["metadata"]
assert d["metadata"]["deletion_time"], d["metadata"]
assert d["metadata"]["destroyed"] is False, d["metadata"]
assert d["data"] is None, d["data"]
PY
}
check "borrar la última versión la marca como deleted (sin datos)" soft_delete_ok

# Recuperar (undelete) demuestra que el soft delete es reversible.
"$VAULT_BIN" kv undelete -versions=2 secret/demo >/dev/null
"$VAULT_BIN" kv get -format=json secret/demo > state/kv-undeleted.json
undelete_ok() {
  python3 - <<'PY'
import json
d = json.load(open("state/kv-undeleted.json"))["data"]
assert d["data"]["password"] == "nueva-pass-2026", d["data"]
assert not d["metadata"]["deletion_time"], d["metadata"]
PY
}
check "undelete recupera la versión borrada" undelete_ok

# destroy es irreversible: la versión queda marcada destroyed y sin contenido.
"$VAULT_BIN" kv destroy -versions=1 secret/demo >/dev/null
"$VAULT_BIN" kv get -format=json -version=1 secret/demo > state/kv-destroyed.json 2>/dev/null || true
destroy_ok() {
  python3 - <<'PY'
import json
d = json.load(open("state/kv-destroyed.json"))["data"]
assert d["metadata"]["version"] == 1, d["metadata"]
assert d["metadata"]["destroyed"] is True, d["metadata"]
assert d["data"] is None, d["data"]
PY
}
check "destroy elimina el contenido de la versión (irreversible)" destroy_ok

# ---------------------------------------------------------------------------
step "Paso 7 — métricas y guardas de seguridad"
# ---------------------------------------------------------------------------
curl -s -H "X-Vault-Token: $VAULT_TOKEN" "$VAULT_ADDR_LOCAL/v1/sys/metrics?format=prometheus" \
  > state/metrics.txt 2>/dev/null || true
check "telemetry expone métricas en formato Prometheus" \
  bash -c 'grep -q "^vault_core_" "$1"' _ state/metrics.txt
ok "muestras de métricas: $(grep -c '^vault_' state/metrics.txt || true)"

# Sin token, las rutas protegidas deben dar 403.
no_token_code="$(curl -s -o /dev/null -w '%{http_code}' "$VAULT_ADDR_LOCAL/v1/secret/data/demo")"
check "sin token, leer un secreto devuelve 403" test "$no_token_code" = "403"

# El root token no debe estar en ningún archivo del escenario salvo init.json.
root_tok="$(python3 -c 'import json;print(json.load(open("init.json"))["root_token"])')"
leaked=0
if grep -rqs --exclude="init.json" -- "$root_tok" "$WORK_DIR" 2>/dev/null; then leaked=1; fi
check "el root token no aparece fuera de init.json" test "$leaked" -eq 0

check "los datos de Vault viven en data/ (storage file)" \
  bash -c 'test -n "$(find "$1/data" -type f 2>/dev/null | head -1)"' _ "$WORK_DIR"
check "el escenario no versiona data/ ni logs/" \
  bash -c 'grep -qx "data/" "$1" && grep -qx "logs/" "$1"' _ .gitignore

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "configuración, init/unseal, motores kv-v2, versionado y aislamiento verificados"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
