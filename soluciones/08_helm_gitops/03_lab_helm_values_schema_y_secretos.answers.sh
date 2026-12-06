#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03 (08_helm_gitops): values jerárquicos,
#           values.schema.json y secretos fuera del chart.
#
# Verifica: values.schema.json válido y aplicado (rechaza tipos/rangos
# incorrectos y campos desconocidos), precedencia de values en 4 niveles,
# `required` sobre el password, secreto cifrado con ansible-vault que nunca
# está en claro en el repo, render de un Secret de Kubernetes, e `helm get
# values` del release.
#
# Sólo usa el namespace taskflow-helm-values.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/08_helm_gitops/03_lab_helm_values_schema_y_secretos.sh"
WORK_DIR="/tmp/lab-infra-helm-values"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm-values"
OWNER_LABEL="03_lab_helm_values_schema_y_secretos"
NS="taskflow-helm-values"
RELEASE="demo"
VENV="/home/devops/devops-taskflow-tools/venvs/ansible"
VAULT_PW="$WORK_DIR/.vault-password-file"
REQUIRE_HELM="${REQUIRE_HELM:-1}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$REQUIRE_HELM" =~ ^[01]$ ]] || die "REQUIRE_HELM sólo admite 0 o 1"
[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

export PYTHONWARNINGS=ignore

# ---------------------------------------------------------------------------
step "Paso 0 — escenario y toolchain"
# ---------------------------------------------------------------------------
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/chart/values.schema.json" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
command -v helm >/dev/null 2>&1 || die "falta helm"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
[[ -x "$VENV/bin/ansible-vault" ]] || die "falta ansible-vault"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
cd "$WORK_DIR"
ok "escenario y toolchain listos ($(helm version --short 2>/dev/null))"

# ---------------------------------------------------------------------------
step "Paso 1 — values.schema.json: estructura y validación"
# ---------------------------------------------------------------------------
check "el chart trae values.schema.json" test -f chart/values.schema.json
check "el esquema es JSON válido" \
  python3 -c 'import json,sys; json.load(open("chart/values.schema.json"))'
check "el esquema exige environment, replicaCount, image, service y credentials" \
  python3 - <<'PY'
import json, sys
s = json.load(open("chart/values.schema.json"))
need = {"environment", "replicaCount", "image", "service", "credentials"}
sys.exit(0 if need <= set(s.get("required", [])) else 1)
PY
check "environment está restringido por enum" \
  python3 - <<'PY'
import json, sys
s = json.load(open("chart/values.schema.json"))
e = s["properties"]["environment"]
sys.exit(0 if set(e.get("enum", [])) == {"dev", "staging", "prod"} else 1)
PY
check "replicaCount tiene mínimo y máximo" \
  python3 - <<'PY'
import json, sys
r = json.load(open("chart/values.schema.json"))["properties"]["replicaCount"]
sys.exit(0 if r.get("minimum") == 1 and r.get("maximum") == 10 else 1)
PY
check "el esquema prohíbe propiedades desconocidas" \
  python3 -c 'import json,sys; sys.exit(0 if json.load(open("chart/values.schema.json")).get("additionalProperties") is False else 1)'

# Con los defaults, lint debe pasar.
lint_log="$WORK_DIR/state/lint-ok.log"
set +e; helm lint chart/ >"$lint_log" 2>&1; lint_rc=$?; set -e
grep -E 'linted' "$lint_log" | sed 's/^/    /'
if [[ "$REQUIRE_HELM" == "1" ]]; then
  check "los defaults pasan el esquema (lint OK)" test "$lint_rc" -eq 0
else
  warn "REQUIRE_HELM=0: no se exige lint"
fi

# El esquema debe RECHAZAR valores fuera de rango.
bad_range_log="$WORK_DIR/state/lint-bad-range.log"
set +e
helm template "$RELEASE" chart/ --namespace "$NS" --set replicaCount=99 >"$bad_range_log" 2>&1
bad_range_rc=$?
set -e
grep -E 'maximum|Error' "$bad_range_log" | head -2 | sed 's/^/    /'
check "replicaCount=99 es rechazado por el esquema" test "$bad_range_rc" -ne 0
check "el error menciona el máximo del esquema" grep -q 'maximum' "$bad_range_log"

# El esquema debe RECHAZAR un tipo incorrecto.
bad_type_log="$WORK_DIR/state/lint-bad-type.log"
set +e
helm template "$RELEASE" chart/ --namespace "$NS" --set replicaCount=abc >"$bad_type_log" 2>&1
bad_type_rc=$?
set -e
check "'abc' como replicaCount es rechazado (tipo incorrecto)" test "$bad_type_rc" -ne 0

# El esquema debe RECHAZAR un enum inválido.
bad_enum_log="$WORK_DIR/state/lint-bad-enum.log"
set +e
helm template "$RELEASE" chart/ --namespace "$NS" --set environment=qa >"$bad_enum_log" 2>&1
bad_enum_rc=$?
set -e
grep -E "must be one of|enum" "$bad_enum_log" | head -2 | sed 's/^/    /' || true
check "environment=qa es rechazado por el enum" test "$bad_enum_rc" -ne 0
check "el error enumera los valores permitidos" grep -q 'must be one of' "$bad_enum_log"

# El esquema debe RECHAZAR propiedades desconocidas.
bad_extra_log="$WORK_DIR/state/lint-bad-extra.log"
set +e
helm template "$RELEASE" chart/ --namespace "$NS" --set inventado=true >"$bad_extra_log" 2>&1
bad_extra_rc=$?
set -e
grep -E "additional properties" "$bad_extra_log" | head -1 | sed 's/^/    /' || true
check "una propiedad desconocida es rechazada" test "$bad_extra_rc" -ne 0
check "el error identifica la propiedad no permitida" grep -q "additional properties 'inventado'" "$bad_extra_log"

# ---------------------------------------------------------------------------
step "Paso 2 — precedencia de values (4 niveles)"
# ---------------------------------------------------------------------------
# values.yaml < env/dev.yaml < env/prod.yaml < --set
prec_log="$WORK_DIR/state/precedencia.log"
helm template "$RELEASE" chart/ --namespace "$NS" \
  -f env/dev.yaml -f env/prod.yaml --set replicaCount=5 >"$prec_log" 2>&1 \
  || { tail -20 "$prec_log" | sed 's/^/    /'; die "el render de precedencia falló"; }

replicas="$(grep -E '^  replicas: ' "$prec_log" | awk '{print $2}')"
entorno="$(grep -E '^    entorno: ' "$prec_log" | awk '{print $2}')"
imagen="$(grep -E 'image: "nginx' "$prec_log" | sed 's/.*"\(.*\)"/\1/')"

check "--set replicaCount=5 gana sobre todos los archivos" test "$replicas" = "5"
check "env/prod.yaml gana sobre env/dev.yaml (entorno=prod)" test "$entorno" = "prod"
check "env/prod.yaml aporta la imagen 1.27-alpine" test "$imagen" = "nginx:1.27-alpine"
ok "precedencia: replicas=$replicas entorno=$entorno imagen=$imagen"

# Y sin --set, el archivo manda.
prec2_log="$WORK_DIR/state/precedencia-sin-set.log"
helm template "$RELEASE" chart/ --namespace "$NS" -f env/dev.yaml -f env/prod.yaml >"$prec2_log" 2>&1
replicas2="$(grep -E '^  replicas: ' "$prec2_log" | awk '{print $2}')"
check "sin --set, prod.yaml fija replicaCount=3" test "$replicas2" = "3"

# ---------------------------------------------------------------------------
step "Paso 3 — secretos fuera del chart"
# ---------------------------------------------------------------------------
check "el secreto está cifrado (encabezado \$ANSIBLE_VAULT)" \
  bash -c 'head -1 "$1" | grep -q "^\$ANSIBLE_VAULT;"' _ env/secret.yaml
check "el secreto NO está en texto plano" \
  bash -c '! grep -q "demo-app-pass-2026" "$1"' _ env/secret.yaml
check "el secreto está ignorado por git" grep -Fq 'env/secret.yaml' .gitignore
check "la contraseña del vault está ignorada por git" grep -Fq '.vault-password-file' .gitignore

# Ningún archivo versionable del chart puede contener el valor real.
if grep -rqs 'demo-app-pass-2026' chart/ env/dev.yaml env/prod.yaml; then
  printf '    \033[31mFALLA:\033[0m el secreto aparece en claro fuera del archivo cifrado\n'
  fail=1
else
  ok "el secreto no aparece en claro en el chart ni en los values de entorno"
fi

# El chart usa required para no aceptar un password vacío.
check "el template usa required para el password" \
  grep -Fq 'required "credentials.password' chart/templates/secret.yaml

vault_view_ok=0
if "$VENV/bin/ansible-vault" view --vault-password-file "$VAULT_PW" env/secret.yaml >/dev/null 2>&1; then
  vault_view_ok=1
fi
check "el secreto es descifrable con la contraseña local (valor no mostrado)" test "$vault_view_ok" -eq 1

# ---------------------------------------------------------------------------
step "Paso 4 — install con el secreto inyectado"
# ---------------------------------------------------------------------------
if helm status "$RELEASE" -n "$NS" >/dev/null 2>&1; then
  helm uninstall "$RELEASE" -n "$NS" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do helm status "$RELEASE" -n "$NS" >/dev/null 2>&1 || break; sleep 1; done
fi

# El secreto se descifra a un archivo temporal fuera del repo y se pasa con -f.
secret_tmp="$(mktemp /tmp/opencode/secret-XXXXXX.yaml)"
trap 'rm -f -- "$secret_tmp"' EXIT
"$VENV/bin/ansible-vault" view --vault-password-file "$VAULT_PW" env/secret.yaml >"$secret_tmp" 2>/dev/null \
  || die "no se pudo descifrar el secreto"

install_log="$WORK_DIR/state/install.log"
helm install "$RELEASE" chart/ --namespace "$NS" --create-namespace \
  -f env/prod.yaml -f "$secret_tmp" >"$install_log" 2>&1 \
  || { tail -20 "$install_log" | sed 's/^/    /'; die "helm install falló"; }
grep -E 'STATUS|REVISION' "$install_log" | sed 's/^/    /'
check "el release queda deployed" grep -q 'STATUS: deployed' "$install_log"

check "el Secret de Kubernetes existe" \
  kubectl get secret "${RELEASE}-taskflow-values-creds" -n "$NS" -o name

pwd_len="$(kubectl get secret "${RELEASE}-taskflow-values-creds" -n "$NS" \
  -o jsonpath='{.data.APP_PASSWORD}' 2>/dev/null | base64 -d 2>/dev/null | wc -c)"
check "el Secret tiene la contraseña inyectada (longitud plausible)" test "$pwd_len" -ge 8

entorno_pod="$(kubectl get deploy "${RELEASE}-taskflow-values" -n "$NS" \
  -o jsonpath='{.metadata.labels.entorno}' 2>/dev/null || echo '')"
check "el Deployment queda con entorno=prod" test "$entorno_pod" = "prod"

replicas_pod="$(kubectl get deploy "${RELEASE}-taskflow-values" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo '')"
check "el Deployment queda con 3 réplicas (prod.yaml)" test "$replicas_pod" = "3"

# ---------------------------------------------------------------------------
step "Paso 5 — helm get values y guardas de alcance"
# ---------------------------------------------------------------------------
vals_log="$WORK_DIR/state/get-values.log"
# OJO: `helm get values` muestra los values aportados por el usuario EN CLARO,
# incluido el password. Por eso se redacta antes de guardarlo en el escenario
# (y en producción se restringe el RBAC sobre `helm get values` y Secrets).
helm get values "$RELEASE" -n "$NS" 2>&1 | sed -E 's/(password:).*/\1 <REDACTADO>/' >"$vals_log"
grep -E 'environment|replicaCount|password' "$vals_log" | sed 's/^/    /'
check "helm get values conserva environment=prod" grep -q 'environment: prod' "$vals_log"
check "helm get values conserva replicaCount=3" grep -q 'replicaCount: 3' "$vals_log"
check "el value sensible aparece redactado en el log" grep -q 'password: <REDACTADO>' "$vals_log"

# El password SÍ queda guardado en el release (es un Secret del cluster), pero
# no debe estar en ningún archivo del escenario en claro.
if grep -rqs 'demo-app-pass-2026' state/ 2>/dev/null; then
  printf '    \033[31mFALLA:\033[0m el secreto quedó en claro en los logs del escenario\n'
  fail=1
else
  ok "el secreto no quedó en claro en los logs del escenario"
fi

check "el namespace $NS es el del lab" kubectl get ns "$NS" -o name
check "monitoring sigue intacto" \
  bash -c 'test "$(kubectl get ns monitoring -o name 2>/dev/null | wc -l)" -eq 1'
check "el release no está en monitoring" \
  bash -c '! helm list -n monitoring -q 2>/dev/null | grep -x "$1" >/dev/null' _ "$RELEASE"

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "values.schema.json, precedencia y manejo de secretos correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
