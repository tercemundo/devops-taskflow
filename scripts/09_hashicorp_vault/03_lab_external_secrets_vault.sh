#!/usr/bin/env bash
# ============================================================================
# LAB 03 — Vault en Kubernetes + External Secrets Operator
# Módulo: 09_hashicorp_vault
#
# Deja instalado y listo en el cluster k3d:
#   . Vault (chart hashicorp 0.35.0, appVersion 2.2.2) en taskflow-vault:
#     standalone con PVC, INICIALIZADO y DESELLADO, motor kv-v2 en secret/
#     con app/config cargado, política app-reader y un token acotado
#   . External Secrets Operator (chart 2.15.0) en taskflow-eso
#   . namespace taskflow-eso-app (VACÍO: ahí practica el ejercicio)
#
# El generador NO crea el SecretStore ni el ExternalSecret: eso es el
# ejercicio. Deja el token de Vault en state/app-token (0600) para que el
# estudiante lo cargue en un Secret de Kubernetes.
#
# El ciclo que practica: Secret → SecretStore → ExternalSecret → Secret de
# k8s sincronizado, rotación, y qué pasa si el token es inválido o Vault
# está sellado.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-vault-eso"
EXPECTED_WORK_DIR="/tmp/lab-infra-vault-eso"
OWNER="03_lab_external_secrets_vault"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
VAULT_NS="taskflow-vault"
ESO_NS="taskflow-eso"
APP_NS="taskflow-eso-app"
VAULT_CHART_VER="0.35.0"
VAULT_APP_VER="2.2.2"
ESO_CHART_VER="2.15.0"
LOCAL_PF_PORT="18200"          # puerto local para port-forward (host → vault)
VAULT_SVC="http://vault.${VAULT_NS}.svc.cluster.local:8200"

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
step "Verificar toolchain (helm, kubectl, curl, python3)"
for bin in helm kubectl curl python3; do
  command -v "$bin" >/dev/null 2>&1 || {
    if [[ -x "$TOOLS_DIR/bin/$bin" ]]; then export PATH="$TOOLS_DIR/bin:$PATH"; else die "falta $bin en el PATH"; fi
  }
done
[[ -n "${KUBECONFIG:-}" ]] || export KUBECONFIG="$TOOLS_DIR/kubeconfig"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
printf '  %s\n' "$(helm version --short)"
printf '  %s\n' "$(kubectl version --client 2>/dev/null | head -1)"

mkdir -p "$WORK_DIR"/{state,manifests}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Namespaces -------------------------------------------------------------
ensure_ns() {  # ensure_ns <ns>
  local ns="$1"
  if kubectl get ns "$ns" >/dev/null 2>&1; then
    # Adoptada si es nuestra (label) o está vacía; si tiene contenido ajeno, abortar.
    if [[ "$(kubectl get ns "$ns" -o jsonpath='{.metadata.labels.taskflow\.io/lab-owner}' 2>/dev/null || true)" == "$OWNER" ]]; then
      echo "  $ns ya existe (de este lab)"
    else
      local n
      n="$(kubectl get all -n "$ns" --no-headers 2>/dev/null | wc -l || echo 0)"
      if [[ "${n:-0}" -eq 0 ]]; then
        kubectl label ns "$ns" "taskflow.io/lab-owner=$OWNER" --overwrite >/dev/null
        echo "  $ns existía vacío: adoptado para este lab"
      else
        die "$ns existe con contenido ajeno; no se toca"
      fi
    fi
  else
    kubectl create ns "$ns" >/dev/null
    kubectl label ns "$ns" "taskflow.io/lab-owner=$OWNER" >/dev/null
    echo "  $ns creado"
  fi
}
step "Namespaces ($VAULT_NS, $ESO_NS, $APP_NS)"
ensure_ns "$VAULT_NS"; ensure_ns "$ESO_NS"; ensure_ns "$APP_NS"

# --- Repos Helm -------------------------------------------------------------
step "Repos Helm (hashicorp, external-secrets)"
helm repo add hashicorp https://helm.releases.hashicorp.com >/dev/null 2>&1 || true
helm repo add external-secrets https://charts.external-secrets.io >/dev/null 2>&1 || true
helm repo update hashicorp external-secrets >/dev/null 2>&1 || true

# --- Vault ------------------------------------------------------------------
install_vault() {
  cat <<'EOF' > "$WORK_DIR/manifests/vault-values.yaml"
# Vault standalone para el lab: UNA réplica, sin injector (no usamos sidecar
# de inyección: External Secrets lee por API) y sin UI.
# En producción: TLS obligatorio, HA con Raft (3-5) y auto-unseal con KMS.
injector:
  enabled: false
server:
  enabled: true
  image:
    repository: "hashicorp/vault"
    tag: "2.2.2"
  dev:
    enabled: false
  standalone:
    enabled: true
    config: |
      ui = false
      disable_mlock = true
      storage "file" {
        path = "/vault/data"
      }
      listener "tcp" {
        address     = "0.0.0.0:8200"
        tls_disable = true
      }
      api_addr     = "http://vault.taskflow-vault.svc.cluster.local:8200"
      cluster_addr = "http://localhost:8201"
  dataStorage:
    enabled: true
    size: 64Mi
    storageClass: local-path
  auditStorage:
    enabled: false
  ui:
    enabled: false
  telemetry:
    prometheus_retention_time: "30s"
    disable_hostname: true
EOF
  helm upgrade --install vault hashicorp/vault \
    --version "$VAULT_CHART_VER" \
    --namespace "$VAULT_NS" \
    --values "$WORK_DIR/manifests/vault-values.yaml" \
    --wait --timeout 300s >/dev/null
}

step "Instalar Vault (chart hashicorp $VAULT_CHART_VER, app $VAULT_APP_VER)"
if helm status vault -n "$VAULT_NS" >/dev/null 2>&1; then
  echo "  release vault ya existe: se reutiliza"
else
  install_vault
fi
# OJO: NO se espera a `condition=Ready` del pod. El readinessProbe del chart es
# `vault status`, que devuelve exit 2 mientras el Vault está sellado. Un Vault
# recién instalado está sellado, así que el pod nunca llega a Ready hasta
# desellarlo: esperar Ready acá es un bloqueo garantizado de 300s.
# Se espera que el contenedor arranque y que el listener responda.
kubectl wait --for=jsonpath='{.status.containerStatuses[0].started}'=true \
  pod/vault-0 -n "$VAULT_NS" --timeout=300s >/dev/null
echo "  vault-0 iniciado (el probe Ready se cumple recién tras desellar)"

# --- Port-forward + init/unseal (setup, no es parte del ejercicio) ----------
step "Inicializar y desellar Vault (setup)"
PF_PID=""
start_pf() {
  # Se hace port-forward contra el POD, no contra el Service: con el Vault
  # todavía sellado el pod no está Ready, y el Service sólo enruta a endpoints
  # Ready (con --wait el port-forward al svc falla).
  kubectl port-forward -n "$VAULT_NS" pod/vault-0 "$LOCAL_PF_PORT:8200" \
    > "$WORK_DIR/state/pf.log" 2>&1 &
  PF_PID=$!
  local i
  for i in $(seq 1 60); do
    curl -s -m 1 -o /dev/null "http://127.0.0.1:$LOCAL_PF_PORT/v1/sys/health" && return 0
    # Si el port-forward murió, no tiene sentido seguir esperando.
    kill -0 "$PF_PID" 2>/dev/null || return 1
    sleep 0.25
  done
  return 1
}
stop_pf() { [[ -n "$PF_PID" ]] && kill "$PF_PID" 2>/dev/null || true; wait "$PF_PID" 2>/dev/null || true; PF_PID=""; }
trap stop_pf EXIT
start_pf || { tail -5 "$WORK_DIR/state/pf.log" 2>/dev/null || true; die "no se pudo hacer port-forward al Vault"; }
BASE="http://127.0.0.1:$LOCAL_PF_PORT"

health() { curl -s -m 3 "$BASE/v1/sys/health" || true; }
INIT="$WORK_DIR/state/vault-init.json"

if [[ "$(health | python3 -c 'import json,sys;print(json.load(sys.stdin).get("initialized"))' 2>/dev/null || true)" == "False" ]]; then
  curl -s -X PUT -H 'Content-Type: application/json' \
    --data '{"secret_shares":1,"secret_threshold":1}' \
    "$BASE/v1/sys/init" > "$INIT"
  chmod 600 "$INIT"
  echo "  Vault inicializado (1 share / 1 threshold; init guardado en 0600)"
elif [[ ! -f "$INIT" ]]; then
  die "el Vault ya está inicializado pero falta $INIT; corré el cleanup y rehacé el escenario"
fi

if [[ "$(health | python3 -c 'import json,sys;print(json.load(sys.stdin).get("sealed"))' 2>/dev/null || true)" == "True" ]]; then
  # La API de init devuelve `keys_base64` (el CLI devuelve `unseal_keys_b64`):
  # este init se hizo por curl, así que la clave está en keys_base64.
  VK="$(python3 -c 'import json;print(json.load(open("'$INIT'"))["keys_base64"][0])')"
  python3 -c 'import json,sys;print(json.dumps({"key":sys.argv[1]}))' "$VK" > "$WORK_DIR/state/.u.json"
  chmod 600 "$WORK_DIR/state/.u.json"
  curl -s -X PUT -H 'Content-Type: application/json' \
    --data @"$WORK_DIR/state/.u.json" "$BASE/v1/sys/unseal" -o /dev/null
  rm -f "$WORK_DIR/state/.u.json"
  echo "  Vault desellado"
else
  echo "  Vault ya estaba desellado"
fi
[[ "$(health | python3 -c 'import json,sys;print(json.load(sys.stdin).get("sealed"))')" == "False" ]] \
  || die "el Vault sigue sellado"

ROOT_TOKEN="$(python3 -c 'import json;print(json.load(open("'$INIT'"))["root_token"])')"

# Motor kv-v2 en secret/ (en Vault 2.x NO existe por defecto) + datos de la app.
step "Motor kv-v2 y secreto de la aplicación"
code="$(curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $ROOT_TOKEN" "$BASE/v1/sys/mounts/secret")"
if [[ "$code" != "200" ]]; then
  curl -s -X POST -H "X-Vault-Token: $ROOT_TOKEN" -H 'Content-Type: application/json' \
    --data '{"type":"kv","options":{"version":"2"}}' \
    "$BASE/v1/sys/mounts/secret" -o /dev/null -w '  mount secret/ HTTP=%{http_code}\n'
else
  echo "  motor secret/ ya existe"
fi
APP_PASSWORD="$(python3 -c 'import secrets;print("eso-" + secrets.token_urlsafe(9))')"
curl -s -X POST -H "X-Vault-Token: $ROOT_TOKEN" -H 'Content-Type: application/json' \
  --data "{\"data\":{\"username\":\"taskflow\",\"password\":\"$APP_PASSWORD\"}}" \
  "$BASE/v1/secret/data/app/config" -o /dev/null -w '  write secret/app/config HTTP=%{http_code}\n'
unset APP_PASSWORD   # no queda en el entorno ni en el log (sólo se imprime el código HTTP)

# Política de mínimo privilegio + token para External Secrets.
step "Política app-reader y token acotado"
cat <<'EOF' > "$WORK_DIR/manifests/app-reader.hcl"
# Lo MÍNIMO que External Secrets necesita para leer los secretos de la app:
# leer los datos (kv v2 => secret/data/...) y listar metadata.
# Ni sys/, ni escribir, ni otros paths.
path "secret/data/app/*" {
  capabilities = ["read"]
}
path "secret/metadata/app/*" {
  capabilities = ["read"]
}
EOF
python3 -c 'import json,sys;print(json.dumps({"policy":open(sys.argv[1]).read()}))' \
  "$WORK_DIR/manifests/app-reader.hcl" > "$WORK_DIR/state/.p.json"
curl -s -X PUT -H "X-Vault-Token: $ROOT_TOKEN" -H 'Content-Type: application/json' \
  --data @"$WORK_DIR/state/.p.json" "$BASE/v1/sys/policies/acl/app-reader" -o /dev/null
rm -f "$WORK_DIR/state/.p.json"

# El token anterior se revoca (si quedó registrado) antes de crear el nuevo.
if [[ -f "$WORK_DIR/state/app-token-accessor" ]]; then
  old_acc="$(cat "$WORK_DIR/state/app-token-accessor")"
  if [[ -n "$old_acc" ]]; then
    python3 -c 'import json,sys;print(json.dumps({"accessor":sys.argv[1]}))' "$old_acc" > "$WORK_DIR/state/.r.json"
    curl -s -X POST -H "X-Vault-Token: $ROOT_TOKEN" -H 'Content-Type: application/json' \
      --data @"$WORK_DIR/state/.r.json" "$BASE/v1/auth/token/revoke-accessor" -o /dev/null || true
    rm -f "$WORK_DIR/state/.r.json"
  fi
fi
curl -s -X POST -H "X-Vault-Token: $ROOT_TOKEN" -H 'Content-Type: application/json' \
  --data '{"policies":["app-reader"],"ttl":"24h","no_parent":true}' \
  "$BASE/v1/auth/token/create" > "$WORK_DIR/state/.t.json"
chmod 600 "$WORK_DIR/state/.t.json"
# sys.stdout.write y NO print: print() agrega un "\n" final, y External Secrets
# rechaza el token con "contains non-printable characters". El archivo tiene que
# contener el token exacto, sin salto de línea.
python3 -c 'import json,sys;sys.stdout.write(json.load(open("state/.t.json"))["auth"]["client_token"])' > "$WORK_DIR/state/app-token"
python3 -c 'import json,sys;sys.stdout.write(json.load(open("state/.t.json"))["auth"]["accessor"])' > "$WORK_DIR/state/app-token-accessor"
rm -f "$WORK_DIR/state/.t.json"
chmod 600 "$WORK_DIR/state/app-token" "$WORK_DIR/state/app-token-accessor"
echo "  token creado (política app-reader, ttl 24h): $(wc -c < "$WORK_DIR/state/app-token") bytes en state/app-token"

# Autoprueba del token: puede leer, NO puede escribir ni ver sys/.
tok="$(cat "$WORK_DIR/state/app-token")"
rc="$(curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $tok" "$BASE/v1/secret/data/app/config")"
rw="$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Vault-Token: $tok" -H 'Content-Type: application/json' \
  --data '{"data":{"x":"y"}}' "$BASE/v1/secret/data/app/config")"
rs="$(curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $tok" "$BASE/v1/sys/mounts")"
echo "  autoprueba: read=$rc (200) write=$rw (403) sys/mounts=$rs (403)"
[[ "$rc" == "200" && "$rw" == "403" && "$rs" == "403" ]] || die "el token no quedó bien acotado"
unset tok rc rw rs

# --- External Secrets Operator ---------------------------------------------
step "Instalar External Secrets Operator (chart $ESO_CHART_VER)"
cat <<'EOF' > "$WORK_DIR/manifests/eso-values.yaml"
# El operador instala: controller + webhook + cert-controller.
# serviceMonitor false: el lab no configura scraping de sus métricas.
installCRDs: true
serviceMonitor:
  enabled: false
EOF
if helm status external-secrets -n "$ESO_NS" >/dev/null 2>&1; then
  echo "  release external-secrets ya existe: se reutiliza"
else
  helm upgrade --install external-secrets external-secrets/external-secrets \
    --version "$ESO_CHART_VER" \
    --namespace "$ESO_NS" \
    --values "$WORK_DIR/manifests/eso-values.yaml" \
    --wait --timeout 300s >/dev/null
fi
kubectl wait --for=condition=Available deployment --all -n "$ESO_NS" --timeout=300s >/dev/null
echo "  deployments de ESO Available:"
kubectl get deployments -n "$ESO_NS" -o name | sed 's/^/    /'

# CRDs (cluster-scoped): quedan instalados por el chart.
n_crds="$(kubectl get crd 2>/dev/null | grep -c 'external-secrets.io' || true)"
echo "  CRDs de external-secrets.io instalados: $n_crds"

cat <<'EOF' > "$WORK_DIR/.gitignore"
state/
*.log
EOF

cat <<'EOF' > "$WORK_DIR/state/eso-status.txt"
EOF
kubectl get pods -n "$ESO_NS" --no-headers > "$WORK_DIR/state/eso-status.txt" 2>/dev/null || true

cat <<EOF
=================================================================
LAB 03 — VAULT + EXTERNAL SECRETS LISTO EN: $WORK_DIR
VAULT:      release vault/$VAULT_NS (standalone, desellado)
ESO:        release external-secrets/$ESO_NS
APP NS:     $APP_NS (vacío: acá practica el ejercicio)
TOKEN:      $WORK_DIR/state/app-token (política app-reader, 0600)

CONSIGNA (External Secrets: del Vault al Secret de Kubernetes):
1. Cargá el token de Vault en un Secret del namespace de la app:
   kubectl create secret generic vault-token \\
     -n $APP_NS --from-file=token=$WORK_DIR/state/app-token
   # el token sale del archivo: nunca en el historial ni en un manifiesto

2. Creá el SecretStore (vínculo con el Vault):
   apiVersion: external-secrets.io/v1
   kind: SecretStore
   metadata: {name: vault-backend, namespace: $APP_NS}
   spec:
     provider:
       vault:
         server: $VAULT_SVC
         path: secret
         version: v2
         auth:
           tokenSecretRef: {name: vault-token, key: token}
   kubectl apply -f secretstore.yaml
   kubectl wait --for=condition=Ready secretstore/vault-backend \\
     -n $APP_NS --timeout=60s

3. Creá el ExternalSecret (QUÉ leer y en QUÉ Secret escribir):
   apiVersion: external-secrets.io/v1
   kind: ExternalSecret
   metadata: {name: app-config, namespace: $APP_NS}
   spec:
     refreshInterval: 30s
     secretStoreRef: {name: vault-backend, kind: SecretStore}
     target: {name: app-secret, creationPolicy: Owner}
     data:
       - secretKey: APP_USERNAME
         remoteRef: {key: app/config, property: username}
       - secretKey: APP_PASSWORD
         remoteRef: {key: app/config, property: password}
   # En ~5s: kubectl get secret app-secret -n $APP_NS
   # Notá: el Secret NO se versiona en git; en git va el ExternalSecret.

4. ROTACIÓN: cambiá el password en Vault y esperá el refreshInterval:
   kubectl port-forward -n $VAULT_NS svc/vault $LOCAL_PF_PORT:8200 &
   curl -s -X POST -H "X-Vault-Token: \$(cat $WORK_DIR/state/app-token)" \\
     ...  # el app-reader no puede escribir: usá root (state/vault-init.json)
   # mirá how long tarda el Secret de k8s en actualizarse solo

5. FALLAS (diagnóstico):
   - token inválido → SecretStore Ready=False / SecretSyncedError
   - Vault sellado   → could not get secret data from provider
   y comprobá que el Secret ya creado NO se borra al fallar el sync.

6. BONUS: ClusterSecretStore (cluster-scoped) + un ExternalSecret en otro
   namespace; y creationPolicy: Orphan (el Secret sobrevive al ExternalSecret).

7. Validación completa con respuestas:
   bash soluciones/09_hashicorp_vault/03_lab_external_secrets_vault.answers.sh

El lab usa los namespaces $VAULT_NS / $ESO_NS / $APP_NS.
Cleanup (desinstala charts y borra namespaces):
VAULT_CLEANUP_CONFIRM=taskflow-vault-eso bash cleanup/09_hashicorp_vault/03_lab_external_secrets_vault.cleanup.sh
⚠️ El cleanup borra PRIMERO los ExternalSecret (tienen finalizer): si se
   desinstala ESO antes, los namespaces quedan colgados en Terminating.
=================================================================
EOF
