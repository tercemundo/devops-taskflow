#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 04: módulos, outputs, plan -destroy como ensayo,
#           import y destrucción segura de lo que creó el lab.
#
# Aplica el módulo (crea SÓLO taskflow-tf-mod-uno), verifica que el módulo
# sólo LEE monitoring, ensaya plan -destroy SIN ejecutarlo, practica el import
# (state rm + import) y comprueba que monitoring queda fuera del alcance.
# La destrucción real requiere confirmación explícita en el cleanup:
# TERRAFORM_CLEANUP_CONFIRM=taskflow-infra
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.sh"
WORK_DIR="/tmp/lab-infra-tf-modulos"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-modulos"
IAC="$WORK_DIR/iac"
TF_BIN="/home/devops/devops-taskflow-tools/bin/terraform"
TOOLS_BIN="/home/devops/devops-taskflow-tools/bin"
KUBECONFIG_FILE="${KUBECONFIG:-/home/devops/devops-taskflow-tools/kubeconfig}"
TF_PLUGIN_CACHE="${TF_PLUGIN_CACHE:-/home/devops/devops-taskflow-tools/terraform-plugin-cache}"
OWNER_LABEL="04_lab_terraform_modulos_outputs_y_destruccion_segura"
NS_LAB="taskflow-tf-mod-uno"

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

# ---------------------------------------------------------------------------
# Paso 0 — escenario, toolchain y estado previo
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario, toolchain y estado previo"
export PATH="$TOOLS_BIN:$PATH"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$IAC/main.tf" || ! -x "$TF_BIN" ]]; then
  warn "escenario o toolchain ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ -x "$TF_BIN" ]] || die "falta $TF_BIN"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
command -v kubectl >/dev/null 2>&1 || die "este lab necesita kubectl"
[[ -f "$KUBECONFIG_FILE" ]] || die "falta el kubeconfig: $KUBECONFIG_FILE"

export KUBECONFIG="$KUBECONFIG_FILE"
export TF_PLUGIN_CACHE_DIR="$TF_PLUGIN_CACHE"
mkdir -p "$TF_PLUGIN_CACHE"
cd "$IAC"

ns_list() {
  kubectl get namespaces -o json \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print("\n".join(sorted(i["metadata"]["name"] for i in d["items"])))'
}
NS_ANTES="$(ns_list)"
[[ -n "$NS_ANTES" ]] || die "kubectl no pudo listar namespaces"
LAB_EXISTIA="0"
grep -Fxq "$NS_LAB" <<<"$NS_ANTES" && LAB_EXISTIA="1"
ok "cluster accesible: $(wc -l <<<"$NS_ANTES") namespaces antes"

step "Paso 1 — estructura: módulo, dos instancias y outputs"
check "módulo con variable create" grep -Eq '^variable[[:space:]]+"create"' modules/namespace/main.tf
check "módulo crea con count" grep -Fq 'count = var.create ? 1 : 0' modules/namespace/main.tf
check "módulo lee cuando create = false" \
  grep -Fq 'count = var.create ? 0 : 1' modules/namespace/main.tf
check "módulo con output name" grep -Fq 'output "name"' modules/namespace/main.tf
check "módulo con output created" grep -Fq 'output "created"' modules/namespace/main.tf
check "módulo con versions.tf propio" test -f modules/namespace/versions.tf
check "instancia que crea el namespace del lab" \
  grep -Fq 'module "namespace_lab"' main.tf
check "instancia que reusa monitoring" \
  grep -Fq 'module "namespace_reusado"' main.tf
check "reusa con create = false" \
  bash -c 'grep -A4 "module \"namespace_reusado\"" "$1" | grep -q "create = false"' _ main.tf
check "source del módulo relativo" grep -Fq 'source = "./modules/namespace"' main.tf
check "output resumen" grep -Fq 'output "resumen"' outputs.tf
check "estado ignorado por git" grep -Fq '*.tfstate' .gitignore

if sed 's/#.*//' ./*.tf modules/namespace/*.tf ./*.tfvars | grep -qE 'kubectl[[:space:]]+delete|terraform[[:space:]]+destroy'; then
  printf '    \033[31mFALLA:\033[0m la configuración contiene destrucciones\n'
  fail=1
else
  ok "la configuración .tf no contiene destrucciones"
fi
if grep -RqsE '(password|passwd|secret|token|api[_-]?key)[[:space:]]*[:=]' --include='*.tf' --include='*.tfvars' .; then
  printf '    \033[31mFALLA:\033[0m clave con apariencia de secreto en los .tf\n'
  fail=1
else
  ok "sin claves con apariencia de secreto en los archivos"
fi
fmt_out="$("$TF_BIN" fmt -check -recursive 2>&1)" && fmt_rc=0 || fmt_rc=$?
[[ "$fmt_rc" -eq 0 ]] && ok "terraform fmt -check sin diferencias" \
  || warn "fmt -check devolvió: $fmt_out"

step "Paso 2 — init y validate"
init_log="$WORK_DIR/state/init.log"
"$TF_BIN" init -no-color >"$init_log" 2>&1 || { sed 's/^/    /' "$init_log"; die "terraform init falló"; }
check "init completado" grep -q 'Terraform has been successfully initialized' "$init_log"
check "módulos descargados por init" test -d .terraform/modules
check "lock file con kubernetes" grep -Fq 'registry.terraform.io/hashicorp/kubernetes' .terraform.lock.hcl
validate_out="$("$TF_BIN" validate -no-color 2>&1)" || { printf '%s\n' "$validate_out"; die "terraform validate falló"; }
check "validate sin errores ni warnings" \
  bash -c 'grep -q "Success! The configuration is valid." <<<"$1" && ! grep -qi "Warning" <<<"$1"' _ "$validate_out"

step "Paso 3 — apply real (crea sólo el namespace del lab)"
# Escenario regenerado con el namespace ya en el cluster: se importa antes de
# aplicar para no chocar con un objeto que ya existe.
if kubectl get namespace "$NS_LAB" >/dev/null 2>&1 \
   && ! "$TF_BIN" state list 2>/dev/null | grep -q 'module.namespace_lab.kubernetes_namespace_v1.this\[0\]'; then
  warn "el namespace existe pero no está en el estado: se importa"
  "$TF_BIN" import -no-color "module.namespace_lab.kubernetes_namespace_v1.this[0]" "$NS_LAB" >/dev/null \
    || die "no se pudo importar $NS_LAB"
  ok "namespace importado al estado de Terraform"
fi
apply_log="$WORK_DIR/state/apply.log"
set +e
"$TF_BIN" apply -auto-approve -input=false -no-color >"$apply_log" 2>&1
apply_rc=$?
set -e
if [[ "$apply_rc" -ne 0 ]]; then
  sed 's/^/    /' "$apply_log"
  die "terraform apply falló (exit $apply_rc)"
fi
if [[ "$LAB_EXISTIA" == "1" ]]; then
  check "el namespace ya existía: apply informa sin cambios" grep -q 'No changes' "$apply_log"
else
  check "apply informa 1 added" grep -q 'Apply complete! Resources: 1 added, 0 changed, 0 destroyed.' "$apply_log"
fi
grep -E 'Apply complete|No changes' "$apply_log" | sed 's/^/    /'

state_list="$("$TF_BIN" state list)"
printf '%s\n' "$state_list" | sed 's/^/    /'
managed_count="$(grep -cv '^module\..*\.data\.' <<<"$state_list" || true)"
check "el estado sólo gestiona el namespace del lab (1 recurso)" \
  bash -c 'test "$(grep -cv "^module\..*\.data\." <<<"$1")" -eq 1 && grep -q "module.namespace_lab.kubernetes_namespace_v1.this\[0\]" <<<"$1"' _ "$state_list"

ns_json="$(kubectl get namespace "$NS_LAB" -o json)"
python3 - "$ns_json" "$OWNER_LABEL" <<'PY'
import json
import sys

namespace = json.loads(sys.argv[1])
owner = sys.argv[2]
labels = namespace["metadata"].get("labels", {})

assert namespace["status"]["phase"] == "Active"
assert labels.get("app.kubernetes.io/managed-by") == "terraform"
assert labels.get("taskflow.lab/owner") == owner
assert labels.get("taskflow.lab/exercise") == "04-modulos"
print("    OK: namespace Active con labels del módulo")
PY
ok "namespace $NS_LAB creado por el módulo"

step "Paso 4 — outputs del módulo"
outputs_json="$("$TF_BIN" output -json)"
python3 - "$outputs_json" <<'PY'
import json
import sys

outputs = json.loads(sys.argv[1])
assert outputs["namespace_creado"]["value"] == "taskflow-tf-mod-uno"
assert outputs["namespace_reusado"]["value"] == "monitoring"
resumen = outputs["resumen"]["value"]
assert resumen["creado"] == "taskflow-tf-mod-uno (created=true)"
assert resumen["reusado"] == "monitoring (created=false)"
print("    OK:", resumen)
PY
ok "outputs: creado con created=true, reusado con created=false"

step "Paso 5 — reuso: monitoring sólo se lee"
check "monitoring sigue Active" \
  bash -c 'kubectl get namespace monitoring -o jsonpath="{.status.phase}" | grep Active >/dev/null' _
check "monitoring NO está en el estado" \
  bash -c '! terraform state list | grep monitoring >/dev/null' _
check "el módulo de reuso tiene create = false" \
  bash -c 'grep -A4 "module \"namespace_reusado\"" "$1" | grep -q "create = false"' _ main.tf

step "Paso 6 — plan -destroy como ensayo (NO se ejecuta)"
destroy_plan_log="$WORK_DIR/state/plan-destroy.log"
set +e
"$TF_BIN" plan -destroy -no-color -detailed-exitcode >"$destroy_plan_log" 2>&1
dp_rc=$?
set -e
check "plan -destroy devuelve 2 (habría destrucciones)" test "$dp_rc" -eq 2
check "plan -destroy propone 1 to destroy" \
  grep -Fq 'Plan: 0 to add, 0 to change, 1 to destroy.' "$destroy_plan_log"
check "el ensayo sólo incluye el namespace del lab" \
  grep -Fq 'module.namespace_lab.kubernetes_namespace_v1.this[0]' "$destroy_plan_log"
check "el ensayo sólo destruiría el namespace del lab" \
  bash -c 'grep "will be destroyed" "$1" | grep -q "module.namespace_lab" && test "$(grep -c "will be destroyed" "$1")" -eq 1' _ "$destroy_plan_log"
check "el ensayo NO destruye el módulo reusado" \
  bash -c '! grep "will be destroyed" "$1" | grep -q "namespace_reusado"' _ "$destroy_plan_log"
check "no existe terraform.tfstate de destrucción" test ! -f terraform.tfstate.backup.destroy
check "el namespace sigue existiendo tras el ensayo" \
  bash -c 'kubectl get namespace '"$NS_LAB"' >/dev/null 2>&1' _
grep -E 'Plan: 0 to add, 0 to change, 1 to destroy\.' "$destroy_plan_log" | sed 's/^/    /'
ok "el ensayo de destrucción no ejecutó nada"

step "Paso 7 — import: state rm + import (práctica segura)"
import_log="$WORK_DIR/state/import.log"
"$TF_BIN" state rm "module.namespace_lab.kubernetes_namespace_v1.this[0]" >/dev/null \
  || die "state rm falló"
check "el recurso salió del estado" \
  bash -c '! terraform state list | grep "module.namespace_lab.kubernetes_namespace_v1.this\[0\]" >/dev/null' _
check "el namespace SIGUE en el cluster (state rm no borra)" \
  bash -c 'kubectl get namespace '"$NS_LAB"' >/dev/null 2>&1' _
"$TF_BIN" import -no-color "module.namespace_lab.kubernetes_namespace_v1.this[0]" "$NS_LAB" \
  >"$import_log" 2>&1 || { sed 's/^/    /' "$import_log"; die "terraform import falló"; }
grep -E 'Import successful|Import complete' "$import_log" | sed 's/^/    /' || true
check "import exitoso" grep -Eqi 'Import (successful|complete)' "$import_log"
check "el recurso volvió al estado" \
  bash -c 'terraform state list | grep "module.namespace_lab.kubernetes_namespace_v1.this\[0\]" >/dev/null' _
plan_after="$WORK_DIR/state/plan-after-import.log"
"$TF_BIN" plan -no-color -out=tfplan >"$plan_after" 2>&1 || die "plan tras import falló"
check "tras importar, el plan no tiene cambios" grep -q 'No changes' "$plan_after"
grep -E 'No changes' "$plan_after" | sed 's/^/    /'

step "Paso 8 — aislamiento: sólo se agregó el namespace del lab"
NS_DESPUES="$(ns_list)"
agregados="$(comm -13 <(printf '%s\n' "$NS_ANTES") <(printf '%s\n' "$NS_DESPUES") || true)"
quitados="$(comm -23 <(printf '%s\n' "$NS_ANTES") <(printf '%s\n' "$NS_DESPUES") || true)"
printf '    agregados: %s\n' "${agregados:-ninguno}"
printf '    quitados:  %s\n' "${quitados:-ninguno}"
check "ningún namespace fue eliminado" test -z "$quitados"
if [[ "$LAB_EXISTIA" == "1" ]]; then
  check "no se agregó ningún namespace nuevo (ya existía)" test -z "$agregados"
else
  check "el único agregado es $NS_LAB" test "$agregados" = "$NS_LAB"
fi

step "Paso 9 — guardas de seguridad"
check "sin destrucciones en los .tf" \
  bash -c '! sed "s/#.*//" "$1"/*.tf "$1"/*.tfvars "$1"/modules/namespace/*.tf | grep -qE "kubectl[[:space:]]+delete|terraform[[:space:]]+destroy"' _ "$IAC"
check "kubeconfig referenciado, no copiado" \
  bash -c '! grep -Rqs "BEGIN.*PRIVATE KEY" "$1"' _ "$WORK_DIR"
check "estado y plan no se versionan" \
  bash -c 'grep -q "*.tfstate" "$1/.gitignore" && grep -q "^tfplan$" "$1/.gitignore"' _ "$IAC"

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "módulos, outputs, ensayo de destrucción, import y aislamiento correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
