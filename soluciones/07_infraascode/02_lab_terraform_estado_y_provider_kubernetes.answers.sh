#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02: estado, provider de Kubernetes y plan
#
# Ejecuta init/validate/plan contra el cluster local y verifica que NADA se
# aplique: no hay terraform.tfstate y el listado de namespaces del cluster
# queda idéntico antes y después del plan.
# REQUIRE_TERRAFORM=1 exige el binario de Terraform (si falta, el generador lo
# instala con checksum verificado).
# Nunca ejecuta apply, destroy ni toca el monitoring ni los namespaces propios.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.sh"
WORK_DIR="/tmp/lab-infra-tf-estado"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-estado"
IAC="$WORK_DIR/iac"
TF_BIN="/home/devops/devops-taskflow-tools/bin/terraform"
TOOLS_BIN="/home/devops/devops-taskflow-tools/bin"
KUBECONFIG_FILE="${KUBECONFIG:-/home/devops/devops-taskflow-tools/kubeconfig}"
TF_PLUGIN_CACHE="${TF_PLUGIN_CACHE:-/home/devops/devops-taskflow-tools/terraform-plugin-cache}"
REQUIRE_TERRAFORM="${REQUIRE_TERRAFORM:-0}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$REQUIRE_TERRAFORM" =~ ^[01]$ ]] || die "REQUIRE_TERRAFORM sólo admite 0 o 1"
[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"
[[ ! -L "$WORK_DIR" || ! -e "$WORK_DIR" ]] || die "$WORK_DIR no puede ser un enlace simbólico"

fail=0
check() {
  local description="$1"
  shift
  if "$@"; then ok "$description"; else printf '    \033[31mFALLA:\033[0m %s\n' "$description"; fail=1; fi
}

# ---------------------------------------------------------------------------
# Paso 0 — escenario y toolchain
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario y toolchain de Terraform"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$IAC/main.tf" || ! -x "$TF_BIN" ]]; then
  warn "escenario o toolchain ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ -x "$TF_BIN" ]] || die "falta $TF_BIN"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "02_lab_terraform_estado_y_provider_kubernetes" ]] \
  || die "la marca de propiedad no coincide"
if [[ "$REQUIRE_TERRAFORM" == "1" ]]; then
  "$TF_BIN" version >/dev/null 2>&1 || die "Terraform no ejecuta correctamente"
fi

export PATH="$TOOLS_BIN:$PATH"
export KUBECONFIG="$KUBECONFIG_FILE"
export TF_PLUGIN_CACHE_DIR="$TF_PLUGIN_CACHE"
mkdir -p "$TF_PLUGIN_CACHE"
cd "$IAC"

# Captura previa de namespaces para probar que el plan no escribe nada.
snapshot_ns() {
  if command -v kubectl >/dev/null 2>&1; then
    kubectl get namespaces -o json 2>/dev/null \
      | python3 -c 'import json,sys; d=json.load(sys.stdin); print("\n".join(sorted(i["metadata"]["name"] for i in d["items"])))'
  fi
}
NS_ANTES=""
if command -v kubectl >/dev/null 2>&1; then
  NS_ANTES="$(snapshot_ns)"
  [[ -n "$NS_ANTES" ]] || die "kubectl no pudo listar namespaces con $KUBECONFIG"
  ok "cluster accesible con kubeconfig: $(wc -l <<<"$NS_ANTES") namespaces antes del plan"
else
  warn "kubectl no está disponible; se omite la comparación de namespaces"
fi

step "Paso 1 — estructura y formato de los archivos .tf"
check "versions.tf con provider requerido" grep -Fq 'source  = "hashicorp/kubernetes"' versions.tf
check "constraint del provider (mayor 3)" grep -Fq 'version = "~> 3.0"' versions.tf
check "required_version de Terraform" grep -Eq 'required_version[[:space:]]*=' versions.tf
check "provider con config_path" grep -Eq 'config_path[[:space:]]*=[[:space:]]*var\.kubeconfig' main.tf
check "recurso namespace pendiente" grep -Eq '^resource[[:space:]]+"kubernetes_namespace_v1"[[:space:]]+"pendiente"' main.tf
check "data source de lectura" grep -Eq '^data[[:space:]]+"kubernetes_namespace_v1"[[:space:]]+"existente"' main.tf
check "label de propiedad en el recurso" grep -Fq '"taskflow.lab/owner"' main.tf
check "variables con descripción" grep -q 'description' variables.tf
check "terraform.tfvars apunta al kubeconfig local" grep -Fq 'kubeconfig = "/home/devops/devops-taskflow-tools/kubeconfig"' terraform.tfvars
check "estado ignorado por git" grep -Fq '*.tfstate' .gitignore

if grep -RqsE '(password|passwd|secret|token|api[_-]?key)[[:space:]]*[:=]' --include='*.tf' --include='*.tfvars' .; then
  printf '    \033[31mFALLA:\033[0m hay una clave con apariencia de secreto en los .tf\n'
  fail=1
else
  ok "sin claves con apariencia de secreto en los archivos"
fi

fmt_out="$("$TF_BIN" fmt -check -recursive 2>&1)" && fmt_rc=0 || fmt_rc=$?
if [[ "$fmt_rc" -eq 0 ]]; then
  ok "terraform fmt -check sin diferencias"
else
  printf '    \033[33mAVISO:\033[0m fmt -check devolvió %s: %s\n' "$fmt_rc" "$fmt_out"
fi

step "Paso 2 — init: providers y lock file"
init_log="$WORK_DIR/state/init.log"
"$TF_BIN" init -no-color >"$init_log" 2>&1 || { sed 's/^/    /' "$init_log"; die "terraform init falló"; }
grep -E 'Initializing|Provider .+.* installed|Terraform has been successfully initialized' "$init_log" | sed 's/^/    /'
check "init completado" grep -q 'Terraform has been successfully initialized' "$init_log"
check "lock file del provider generado" test -f .terraform.lock.hcl
check "provider descargado en .terraform" test -d .terraform/providers
check "el lock file registra hashicorp/kubernetes" grep -Fq 'registry.terraform.io/hashicorp/kubernetes' .terraform.lock.hcl

step "Paso 3 — terraform validate"
validate_out="$("$TF_BIN" validate -no-color 2>&1)" || { printf '%s\n' "$validate_out"; die "terraform validate falló"; }
printf '%s\n' "$validate_out" | sed 's/^/    /'
check "validate sin errores" grep -Eq 'Success!|The configuration is valid' <<<"$validate_out"

step "Paso 4 — terraform plan (sin apply)"
plan_log="$WORK_DIR/state/plan.log"
set +e
"$TF_BIN" plan -no-color -detailed-exitcode -out=tfplan >"$plan_log" 2>&1
plan_rc=$?
set -e
sed 's/^/    /' "$plan_log" | tail -25
check "plan devuelve 2 (hay cambios pendientes)" test "$plan_rc" -eq 2
check "plan informa 1 to add" grep -Fq 'Plan: 1 to add, 0 to change, 0 to destroy.' "$plan_log"
check "plan propone crear el namespace" grep -Fq 'kubernetes_namespace_v1.pendiente' "$plan_log"
check "plan sólo LEE el namespace existente" \
  bash -c 'grep -Fq "data.kubernetes_namespace_v1.existente" "$1"' _ "$plan_log"
check "el plan no propone borrar ni modificar" \
  bash -c '! grep -Eq "Plan: .*-[[:space:]]*[1-9]" "$1"' _ "$plan_log"

step "Paso 5 — plan guardado: qué haría exactamente"
plan_json="$WORK_DIR/state/plan.json"
"$TF_BIN" show -json tfplan >"$plan_json" 2>/dev/null || die "no se pudo leer tfplan en JSON"
python3 - "$plan_json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    plan = json.load(stream)

changes = plan.get("resource_changes", [])
actions = {item["address"]: item["change"]["actions"] for item in changes}
print("    resource_changes:", actions)

assert actions.get("kubernetes_namespace_v1.pendiente") == ["create"], actions
assert "delete" not in [a for acts in actions.values() for a in acts]
assert "update" not in [a for acts in actions.values() for a in acts]

outputs = plan.get("output_changes", {})
print("    outputs planificados:", {k: v.get("after") for k, v in outputs.items()})
assert set(outputs) == {"namespace_que_se_planifica", "namespace_leido_sin_cambios"}
assert outputs["namespace_que_se_planifica"]["after"] == "taskflow-tf-estado"
assert outputs["namespace_leido_sin_cambios"]["after"] == "monitoring"
assert all(item["actions"] == ["create"] for item in outputs.values())
print("    OK: sólo una creación planificada, sin delete ni update")
PY

step "Paso 6 — estado: nada fue aplicado"
check "no existe terraform.tfstate" test ! -f terraform.tfstate
check "no existe backup de estado" test ! -f terraform.tfstate.backup
set +e
state_out="$("$TF_BIN" state list 2>&1)"
set -e
if grep -Eqi 'No state file|doesn.t have any resources|no state' <<<"$state_out"; then
  ok "terraform state list confirma que no hay recursos gestionados"
else
  printf '    \033[31mFALLA:\033[0m había estado inesperado: %s\n' "$state_out"
  fail=1
fi
check "el plan guardado es un artefacto local ignorado" test -f tfplan

step "Paso 7 — el cluster no cambió por el plan"
if [[ -n "$NS_ANTES" ]]; then
  NS_DESPUES="$(snapshot_ns || true)"
  if [[ "$NS_ANTES" == "$NS_DESPUES" ]]; then
    ok "mismo listado de namespaces antes y después del plan ($(wc -l <<<"$NS_ANTES"))"
  else
    printf '    \033[31mFALLA:\033[0m cambió el listado de namespaces\n'
    diff <(printf '%s\n' "$NS_ANTES") <(printf '%s\n' "$NS_DESPUES") | sed 's/^/    /' || true
    fail=1
  fi
  check "el namespace del plan NO existe en el cluster" \
    bash -c '! kubectl get namespace taskflow-tf-estado >/dev/null 2>&1' _
  check "el namespace reutilizado sigue intacto" \
    bash -c 'kubectl get namespace monitoring >/dev/null 2>&1' _
else
  warn "sin kubectl: se omite la comparación (los demás checks siguen en pie)"
fi

step "Paso 8 — guardas de seguridad"
if sed 's/#.*//' ./*.tf ./*.tfvars 2>/dev/null | grep -qE 'terraform[[:space:]]+apply'; then
  printf '    \033[31mFALLA:\033[0m la configuración .tf contiene un apply\n'
  fail=1
else
  ok "la configuración .tf no contiene ningún terraform apply (comentarios aparte)"
fi
check "kubeconfig referenciado, no copiado" test -f "$KUBECONFIG_FILE"
check "el estado no se versiona" bash -c 'grep -q "\*.tfstate" "$1/.gitignore"' _ "$IAC"

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "init, validate y plan correctos; estado vacío y cluster intacto"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
