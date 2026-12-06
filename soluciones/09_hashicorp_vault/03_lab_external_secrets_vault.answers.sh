#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03 (09_hashicorp_vault): Vault en Kubernetes +
#           External Secrets Operator.
#
# Verifica el ciclo completo:
#   . token de Vault cargado en un Secret (desde archivo, nunca impreso)
#   . SecretStore (token auth) Ready con la política de mínimo privilegio
#   . ExternalSecret → Secret de k8s con los valores del Vault (Owner)
#   . rotación: cambio en Vault → Secret actualizado por refreshInterval
#   . token inválido → SecretSyncedError (y el Secret NO se borra)
#   . Vault sellado → error de sync; desellado → se recupera solo
#   . ClusterSecretStore usado desde OTRO namespace (cluster-scoped)
#   . creationPolicy Orphan: el Secret sobrevive al borrado del ExternalSecret
#   . el password nunca aparece en la salida (sólo longitudes y comparaciones)
#
# Re-ejecutable: recrea Secret/SecretStore/ExternalSecret en cada corrida y
# reusa el token vigente del escenario.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/09_hashicorp_vault/03_lab_external_secrets_vault.sh"
WORK_DIR="/tmp/lab-infra-vault-eso"
EXPECTED_WORK_DIR="/tmp/lab-infra-vault-eso"
OWNER_LABEL="03_lab_external_secrets_vault"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
VAULT_NS="taskflow-vault"
ESO_NS="taskflow-eso"
APP_NS="taskflow-eso-app"
CROSS_NS="taskflow-eso-cross"
PF_PORT="18201"                 # propio de las respuestas (el generador usa 18200)
PF_URL="http://127.0.0.1:$PF_PORT"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

for bin in kubectl helm curl python3; do
  command -v "$bin" >/dev/null 2>&1 || {
    if [[ -x "$TOOLS_DIR/bin/$bin" ]]; then export PATH="$TOOLS_DIR/bin:$PATH"; else die "falta $bin"; fi; }
done
[[ -n "${KUBECONFIG:-}" ]] || export KUBECONFIG="$TOOLS_DIR/kubeconfig"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
pf_up() { curl -s -m 2 -o /dev/null "$PF_URL/v1/sys/health"; }
start_pf() {
  pf_up && return 0
  # PF contra el POD: si el Vault está sellado no hay endpoints Ready y el
  # Service no enruta (el generador hace lo mismo por la misma razón).
  kubectl port-forward -n "$VAULT_NS" pod/vault-0 "$PF_PORT:8200" >/dev/null 2>&1 &
  PF_PID=$!
  for _ in $(seq 1 60); do
    pf_up && return 0
    kill -0 "$PF_PID" 2>/dev/null || return 1
    sleep 0.25
  done
  return 1
}
stop_pf() { [[ -n "${PF_PID:-}" ]] && kill "$PF_PID" 2>/dev/null || true; wait "${PF_PID:-}" 2>/dev/null || true; PF_PID=""; }
trap stop_pf EXIT

# Desella el Vault si arrancó sellado (p.ej. corrida anterior interrumpida).
ensure_unsealed() {
  [[ "$(health_field sealed)" == "False" ]] && return 0
  warn "el Vault estaba sellado: se desella con la unseal key del escenario"
  local uvk tmp
  uvk="$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
k = d.get("keys_base64") or d.get("unseal_keys_b64")
print(k[0])' "$WORK_DIR/state/vault-init.json")"
  tmp="$(mktemp /tmp/opencode/unseal-XXXXXX.json)"; chmod 600 "$tmp"
  python3 -c 'import json,sys;print(json.dumps({"key":sys.argv[1]}))' "$uvk" > "$tmp"
  curl -s -X PUT -H 'Content-Type: application/json' \
    --data @"$tmp" "$PF_URL/v1/sys/unseal" -o /dev/null
  rm -f "$tmp"; unset uvk
  [[ "$(health_field sealed)" == "False" ]] || die "no se pudo desellar"
  ok "Vault desellado"
}

# vault_api <método> <ruta> [data-json] [token]
vault_api() {
  local method="$1" path="$2" data="${3:-}" tok="${4:-}"
  local args=(-s -m 10 -X "$method" -H 'Content-Type: application/json')
  [[ -n "$tok" ]] && args+=(-H "X-Vault-Token: $tok")
  [[ -n "$data" ]] && args+=(--data "$data")
  curl "${args[@]}" "$PF_URL$path"
}
health_field() { curl -s -m 3 "$PF_URL/v1/sys/health" | python3 -c "import json,sys;print(json.load(sys.stdin).get('$1'))" 2>/dev/null || echo ""; }

es_condition() {  # es_condition <kind> <name> <ns|-> <tipo>
  local ns_args=()
  [[ "$3" != "-" ]] && ns_args=(-n "$3")
  kubectl get "$1" "$2" "${ns_args[@]}" \
    -o "jsonpath={.status.conditions[?(@.type=='$4')].status}" 2>/dev/null || echo ""
}
es_reason() {
  local ns_args=()
  [[ "$3" != "-" ]] && ns_args=(-n "$3")
  kubectl get "$1" "$2" "${ns_args[@]}" \
    -o "jsonpath={.status.conditions[?(@.type=='Ready')].reason}" 2>/dev/null || echo ""
}
wait_es_ready() {  # wait_es_ready <kind> <name> <ns> <timeout_pasos>
  # Espera SOLO Ready=True (no sale con False: un estado residual de una
  # corrida o refresh anterior daría un falso "listo"). Para observar un
  # fallo, cada paso tiene su propio loop que espera Ready=False.
  local kind="$1" name="$2" ns="$3" max="${4:-30}" i st
  for i in $(seq 1 "$max"); do
    st="$(es_condition "$kind" "$name" "$ns" Ready)"
    [[ "$st" == "True" ]] && return 0
    sleep 2
  done
  return 1
}

# OJO: los checks NO pueden usar `bash -c` con funciones de este script (un
# bash -c arranca un shell nuevo que no las ve). Todos los checks llaman a
# funciones o comandos directamente.

# ---------------------------------------------------------------------------
step "Paso 0 — escenario"
# ---------------------------------------------------------------------------
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
[[ -s "$WORK_DIR/state/app-token" ]] || die "falta el token: $WORK_DIR/state/app-token"
[[ "$(stat -c %a "$WORK_DIR/state/app-token")" == "600" ]] || die "app-token no está en 0600"

kubectl get ns "$VAULT_NS" "$ESO_NS" "$APP_NS" >/dev/null 2>&1 || die "faltan namespaces del lab"
check "release vault instalado en $VAULT_NS" helm status vault -n "$VAULT_NS" >/dev/null
check "release external-secrets instalado en $ESO_NS" helm status external-secrets -n "$ESO_NS" >/dev/null
check "los 3 deployments de ESO están Available" \
  bash -c 'test "$(kubectl get deployments -n '"$ESO_NS"' -o json | python3 -c "import json,sys;d=json.load(sys.stdin);print(sum(1 for i in d[\"items\"] if i[\"status\"].get(\"readyReplicas\",0)==i[\"spec\"][\"replicas\"]))")" = "$(kubectl get deployments -n '"$ESO_NS"' -o name | wc -l)"'
n_crds="$(kubectl get crd 2>/dev/null | grep -c 'external-secrets.io' || true)"
check "CRDs de external-secrets.io presentes" test "${n_crds:-0}" -ge 5

start_pf || die "no se pudo hacer port-forward al Vault"
ensure_unsealed
check "Vault desellado (health por port-forward)" test "$(health_field sealed)" = "False"
ROOT_TOKEN="$(python3 -c 'import json;print(json.load(open("'$WORK_DIR'/state/vault-init.json"))["root_token"])')"
APP_TOKEN_FILE="$WORK_DIR/state/app-token"

# ---------------------------------------------------------------------------
step "Paso 1 — el token de Vault vive en un Secret de Kubernetes"
# ---------------------------------------------------------------------------
# (Re)crear el Secret desde el archivo: el valor nunca pasa por la consola.
kubectl create secret generic vault-token -n "$APP_NS" \
  --from-file=token="$APP_TOKEN_FILE" --dry-run=client -o yaml \
  | kubectl apply -f - >/dev/null
ok "Secret vault-token creado/actualizado desde $APP_TOKEN_FILE"

# El Secret de k8s y el token del archivo deben coincidir (comparación interna).
secret_token_len="$(kubectl get secret vault-token -n "$APP_NS" -o jsonpath='{.data.token}' \
  | base64 -d | wc -c)"
check "el Secret contiene el token (misma longitud que el archivo)" \
  test "$secret_token_len" -eq "$(wc -c < "$APP_TOKEN_FILE")"
# El token no debe colarse en ningún manifiesto: se controla con el prefijo.
tok_prefix="$(head -c 12 "$APP_TOKEN_FILE")"

# ---------------------------------------------------------------------------
step "Paso 2 — SecretStore (auth por token, kv v2)"
# ---------------------------------------------------------------------------
cat <<EOF > "$WORK_DIR/manifests/secretstore.yaml"
# Vínculo con el Vault: server in-cluster, motor kv v2 y auth por token.
# El token vive en un Secret: NUNCA inline en el manifiesto.
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: vault-backend
  namespace: $APP_NS
spec:
  provider:
    vault:
      server: http://vault.$VAULT_NS.svc.cluster.local:8200
      path: secret
      version: v2
      auth:
        tokenSecretRef:
          name: vault-token
          key: token
EOF
kubectl apply -f "$WORK_DIR/manifests/secretstore.yaml" >/dev/null
wait_es_ready SecretStore vault-backend "$APP_NS" 30 || true
check "SecretStore Ready (credenciales válidas)" \
  test "$(es_condition SecretStore vault-backend "$APP_NS" Ready)" = "True"
check "el manifiesto del SecretStore NO contiene el token" \
  bash -c "! grep -qs '$tok_prefix' '$WORK_DIR/manifests/secretstore.yaml'"

# ---------------------------------------------------------------------------
step "Paso 3 — ExternalSecret → Secret de Kubernetes"
# ---------------------------------------------------------------------------
cat <<EOF > "$WORK_DIR/manifests/externalsecret.yaml"
# QUÉ leer del Vault y en QUÉ Secret de k8s escribirlo.
# En git va ESTE manifiesto; el Secret con los valores nunca.
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: app-config
  namespace: $APP_NS
spec:
  refreshInterval: 30s
  secretStoreRef:
    name: vault-backend
    kind: SecretStore
  target:
    name: app-secret
    creationPolicy: Owner
  data:
    - secretKey: APP_USERNAME
      remoteRef:
        key: app/config
        property: username
    - secretKey: APP_PASSWORD
      remoteRef:
        key: app/config
        property: password
EOF
kubectl apply -f "$WORK_DIR/manifests/externalsecret.yaml" >/dev/null
wait_es_ready ExternalSecret app-config "$APP_NS" 45 || true
check "ExternalSecret Ready" \
  test "$(es_condition ExternalSecret app-config "$APP_NS" Ready)" = "True"
check "reason SecretSynced (la última sync fue exitosa)" \
  test "$(es_reason ExternalSecret app-config "$APP_NS")" = "SecretSynced"

sec_exists() { kubectl get secret app-secret -n "$APP_NS" >/dev/null 2>&1; }
check "el Secret target (app-secret) fue creado por ESO" sec_exists

# Los valores del Secret de k8s tienen que ser EXACTAMENTE los del Vault.
# Se comparan sin imprimirlos (rutas absolutas: el cwd no es el escenario).
values_match() {
  python3 - "$APP_NS" "$WORK_DIR" "$PF_PORT" <<'PY'
import base64, json, subprocess, sys, urllib.request
ns, work_dir, pf_port = sys.argv[1], sys.argv[2], sys.argv[3]
def kubectl(*a):
    return subprocess.check_output(["kubectl", *a]).decode()
def vault_get(path, token):
    req = urllib.request.Request(
        f"http://127.0.0.1:{pf_port}{path}",
        headers={"X-Vault-Token": token})
    return json.load(urllib.request.urlopen(req, timeout=10))["data"]["data"]
token = open(f"{work_dir}/state/app-token").read().strip()
src = vault_get("/v1/secret/data/app/config", token)
secret_b64 = json.loads(kubectl("get", "secret", "app-secret", "-n", ns, "-o", "json"))["data"]
got = {k: base64.b64decode(v).decode() for k, v in secret_b64.items()}
assert got["APP_USERNAME"] == src["username"], (got["APP_USERNAME"], "!= vault")
assert got["APP_PASSWORD"] == src["password"], "password no coincide"
assert set(got) == {"APP_USERNAME", "APP_PASSWORD"}, sorted(got)
PY
}
check "los valores del Secret coinciden EXACTAMENTE con el Vault" values_match

len_pw="$(kubectl get secret app-secret -n "$APP_NS" -o jsonpath='{.data.APP_PASSWORD}' | base64 -d | wc -c)"
ok "APP_PASSWORD presente (len=$len_pw, no se imprime el valor)"

# ---------------------------------------------------------------------------
step "Paso 4 — rotación: cambia el Vault, el Secret se actualiza solo"
# ---------------------------------------------------------------------------
# Nuevo password en Vault (por API con root; el app-reader no puede escribir).
new_password="$(python3 -c 'import secrets;print("rot-" + secrets.token_urlsafe(9))')"
code="$(curl -s -o /dev/null -w '%{http_code}' -X POST \
  -H "X-Vault-Token: $ROOT_TOKEN" -H 'Content-Type: application/json' \
  --data "{\"data\":{\"username\":\"taskflow\",\"password\":\"$new_password\"}}" \
  "$PF_URL/v1/secret/data/app/config")"
check "el password nuevo se escribió en Vault (HTTP 200)" test "$code" = "200"
ok "valor no impreso (sólo se compara)"
unset new_password

rotated=0
for i in $(seq 1 45); do
  if values_match 2>/dev/null; then rotated=1; break; fi
  sleep 2
done
check "el Secret de k8s se actualizó solo (refreshInterval 30s)" test "$rotated" -eq 1

# ---------------------------------------------------------------------------
step "Paso 5 — token inválido: el sync falla y el Secret SOBREVIVE"
# ---------------------------------------------------------------------------
# Guardar el token bueno, poner uno inválido y observar el error.
cp -f "$APP_TOKEN_FILE" "$WORK_DIR/state/.app-token-good"
printf 'token-invalido-de-propósito\n' > "$WORK_DIR/state/.app-token-bad"
kubectl create secret generic vault-token -n "$APP_NS" \
  --from-file=token="$WORK_DIR/state/.app-token-bad" --dry-run=client -o yaml \
  | kubectl apply -f - >/dev/null
rm -f "$WORK_DIR/state/.app-token-bad"

bad=0
for i in $(seq 1 45); do
  st="$(es_condition ExternalSecret app-config "$APP_NS" Ready)"
  rs="$(es_reason ExternalSecret app-config "$APP_NS")"
  if [[ "$st" == "False" ]]; then bad=1; break; fi
  sleep 2
done
check "con un token inválido el ExternalSecret pasa a Ready=False" test "$bad" -eq 1
ok "reason=$rs"
check "el mensaje de error viene del proveedor" \
  bash -c "kubectl get externalsecret app-config -n '$APP_NS' -o json | grep -iE 'provider|secret data|permission' >/dev/null"
check "el Secret ya sincronizado NO se borra al fallar el sync" sec_exists

# Restaurar el token bueno.
kubectl create secret generic vault-token -n "$APP_NS" \
  --from-file=token="$WORK_DIR/state/.app-token-good" --dry-run=client -o yaml \
  | kubectl apply -f - >/dev/null
rm -f "$WORK_DIR/state/.app-token-good"
restored=0
for i in $(seq 1 45); do
  [[ "$(es_condition ExternalSecret app-config "$APP_NS" Ready)" == "True" ]] && { restored=1; break; }
  sleep 2
done
check "restaurado el token, el sync vuelve a Ready" test "$restored" -eq 1

# ---------------------------------------------------------------------------
step "Paso 6 — Vault sellado: error de sync y recuperación"
# ---------------------------------------------------------------------------
curl -s -X PUT -H "X-Vault-Token: $ROOT_TOKEN" "$PF_URL/v1/sys/seal" -o /dev/null
check "el Vault quedó sellado (health 503)" \
  bash -c 'test "$(curl -s -o /dev/null -w "%{http_code}" '"$PF_URL"'/v1/sys/health)" = "503"'

sealed_err=0
for i in $(seq 1 45); do
  st="$(es_condition ExternalSecret app-config "$APP_NS" Ready)"
  [[ "$st" == "False" ]] && { sealed_err=1; break; }
  sleep 2
done
check "con el Vault sellado el sync falla (SecretSyncedError)" test "$sealed_err" -eq 1
check "el Secret sigue existiendo (ESO no destruye lo ya sincronizado)" sec_exists

# Desellar por API con la unseal key (nunca en argv).
# El init por API guarda `keys_base64`; por CLI sería `unseal_keys_b64`.
uvk="$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
k = d.get("keys_base64") or d.get("unseal_keys_b64")
print(k[0])' "$WORK_DIR/state/vault-init.json")"
python3 -c 'import json,sys;print(json.dumps({"key":sys.argv[1]}))' "$uvk" > "$WORK_DIR/state/.u.json"
chmod 600 "$WORK_DIR/state/.u.json"
curl -s -X PUT -H 'Content-Type: application/json' \
  --data @"$WORK_DIR/state/.u.json" "$PF_URL/v1/sys/unseal" -o /dev/null
rm -f "$WORK_DIR/state/.u.json"; unset uvk
check "desellado por API (sealed=False)" test "$(health_field sealed)" = "False"

recovered=0
for i in $(seq 1 45); do
  [[ "$(es_condition ExternalSecret app-config "$APP_NS" Ready)" == "True" ]] && { recovered=1; break; }
  sleep 2
done
check "tras desellar, el sync se recupera solo" test "$recovered" -eq 1

# ---------------------------------------------------------------------------
step "Paso 7 — ClusterSecretStore: el store cluster-scoped sirve a OTRO namespace"
# ---------------------------------------------------------------------------
kubectl get ns "$CROSS_NS" >/dev/null 2>&1 || {
  kubectl create ns "$CROSS_NS" >/dev/null
  kubectl label ns "$CROSS_NS" "taskflow.io/lab-owner=$OWNER_LABEL" >/dev/null
}
# El Secret con el token debe existir también en el namespace consumidor.
kubectl create secret generic vault-token -n "$CROSS_NS" \
  --from-file=token="$APP_TOKEN_FILE" --dry-run=client -o yaml | kubectl apply -f - >/dev/null

cat <<EOF > "$WORK_DIR/manifests/clustersecretstore.yaml"
# Cluster-scoped: cualquier namespace puede referenciarlo.
# En producción se combina con un provider RBAC acotado.
apiVersion: external-secrets.io/v1
kind: ClusterSecretStore
metadata:
  name: vault-cluster-backend
spec:
  provider:
    vault:
      server: http://vault.$VAULT_NS.svc.cluster.local:8200
      path: secret
      version: v2
      auth:
        tokenSecretRef:
          name: vault-token
          key: token
          namespace: $CROSS_NS
EOF
kubectl apply -f "$WORK_DIR/manifests/clustersecretstore.yaml" >/dev/null
wait_es_ready ClusterSecretStore vault-cluster-backend - 30 || true
check "ClusterSecretStore Ready" \
  test "$(es_condition ClusterSecretStore vault-cluster-backend "" Ready)" = "True"

cat <<EOF > "$WORK_DIR/manifests/es-cross.yaml"
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: cross-config
  namespace: $CROSS_NS
spec:
  refreshInterval: 30s
  secretStoreRef:
    name: vault-cluster-backend
    kind: ClusterSecretStore
  target:
    name: cross-secret
    creationPolicy: Owner
  data:
    - secretKey: APP_USERNAME
      remoteRef:
        key: app/config
        property: username
EOF
kubectl apply -f "$WORK_DIR/manifests/es-cross.yaml" >/dev/null
wait_es_ready ExternalSecret cross-config "$CROSS_NS" 45 || true
check "ExternalSecret en $CROSS_NS sincroniza vía el ClusterSecretStore" \
  test "$(es_condition ExternalSecret cross-config "$CROSS_NS" Ready)" = "True"
check "el Secret cross-secret existe en el otro namespace" \
  kubectl get secret cross-secret -n "$CROSS_NS" >/dev/null

# ---------------------------------------------------------------------------
step "Paso 8 — creationPolicy: Owner borra, Orphan conserva"
# ---------------------------------------------------------------------------
cat <<EOF > "$WORK_DIR/manifests/es-orphan.yaml"
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: orphan-config
  namespace: $APP_NS
spec:
  refreshInterval: 10s
  secretStoreRef:
    name: vault-backend
    kind: SecretStore
  target:
    name: orphan-secret
    creationPolicy: Orphan
  data:
    - secretKey: APP_USERNAME
      remoteRef:
        key: app/config
        property: username
EOF
kubectl apply -f "$WORK_DIR/manifests/es-orphan.yaml" >/dev/null
wait_es_ready ExternalSecret orphan-config "$APP_NS" 45 || true
check "ExternalSecret Orphan sincronizó" \
  test "$(es_condition ExternalSecret orphan-config "$APP_NS" Ready)" = "True"
check "orphan-secret existe" kubectl get secret orphan-secret -n "$APP_NS" >/dev/null

# Owner: borrar el ExternalSecret borra el Secret.
kubectl delete externalsecret app-config -n "$APP_NS" --wait=true >/dev/null
check "con creationPolicy Owner, borrar el ES borra el Secret" \
  bash -c '! kubectl get secret app-secret -n '"$APP_NS"' >/dev/null 2>&1'

# Orphan: borrar el ExternalSecret deja el Secret.
kubectl delete externalsecret orphan-config -n "$APP_NS" --wait=true >/dev/null
check "con creationPolicy Orphan, el Secret SOBREVIVE al ES" \
  kubectl get secret orphan-secret -n "$APP_NS" >/dev/null

# Limpiar los objetos del paso 8 (el cleanup general no depende de ellos).
kubectl delete secret orphan-secret -n "$APP_NS" --ignore-not-found >/dev/null

# ---------------------------------------------------------------------------
step "Paso 9 — guardas de seguridad"
# ---------------------------------------------------------------------------
# El token no debe aparecer en ningún manifiesto del escenario.
tok_head="$(head -c 12 "$APP_TOKEN_FILE")"
leaked=0
if grep -rqs --include='*.yaml' -- "$tok_head" "$WORK_DIR/manifests" 2>/dev/null; then leaked=1; fi
check "los manifiestos no contienen el token" test "$leaked" -eq 0
check "app-token sigue en 0600" bash -c 'test "$(stat -c %a "$1")" = "600"' _ "$APP_TOKEN_FILE"
# La política app-reader sigue siendo de mínimo privilegio (write 403).
wcode="$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Vault-Token: $(cat "$APP_TOKEN_FILE")" \
  -H 'Content-Type: application/json' --data '{"data":{"x":"y"}}' "$PF_URL/v1/secret/data/app/config")"
check "el token de app-reader NO puede escribir en el Vault (403)" test "$wcode" = "403"

# Recrear app-config (la borré en el paso 8 para la prueba Owner).
kubectl apply -f "$WORK_DIR/manifests/externalsecret.yaml" >/dev/null
wait_es_ready ExternalSecret app-config "$APP_NS" 45 || true
check "app-config recreada y Ready (escenario consistente al salir)" \
  test "$(es_condition ExternalSecret app-config "$APP_NS" Ready)" = "True"

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "SecretStore, ExternalSecret, rotación, fallos y políticas de creación verificados"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
