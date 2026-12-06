#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03: cluster por IaC (plan), namespace con
#           prevent_destroy = true y reuso de namespaces existentes.
#
# Aplica UN namespace nuevo (taskflow-iac-lab) y comprueba:
#   - que el bloque de cluster queda en plan (crear_cluster = false);
#   - que terraform destroy se NIEGA por prevent_destroy;
#   - que monitoring y taskflow-lab sólo se LEE, sin gestionarse;
#   - que no se crea, modifica ni borra ningún otro namespace.
# La destrucción real del namespace requiere confirmación explícita en el
# cleanup: TERRAFORM_CLEANUP_CONFIRM=taskflow-infra
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh"
WORK_DIR="/tmp/lab-infra-tf-namespace"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-namespace"
IAC="$WORK_DIR/iac"
TF_BIN="/home/devops/devops-taskflow-tools/bin/terraform"
TOOLS_BIN="/home/devops/devops-taskflow-tools/bin"
KUBECONFIG_FILE="${KUBECONFIG:-/home/devops/devops-taskflow-tools/kubeconfig}"
TF_PLUGIN_CACHE="${TF_PLUGIN_CACHE:-/home/devops/devops-taskflow-tools/terraform-plugin-cache}"
OWNER_LABEL="03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy"
NS_LAB="taskflow-iac-lab"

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
# Paso 0 — escenario, toolchain y estado previo del cluster
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario, toolchain y estado previo"
export PATH="$TOOLS_BIN:$PATH"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$IAC/namespace.tf" || ! -x "$TF_BIN" ]]; then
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
ok "cluster accesible: $(wc -l <<<"$NS_ANTES") namespaces antes ($( [[ "$LAB_EXISTIA" == 1 ]] && echo "$NS_LAB ya existía" || echo "$NS_LAB todavía no existe"))"

step "Paso 1 — estructura: prevent_destroy, cluster en plan y reuso"
check "versions.tf con kubernetes y null" grep -Fq 'source  = "hashicorp/null"' versions.tf
check "provider con config_path" grep -Eq 'config_path[[:space:]]*=[[:space:]]*var\.kubeconfig' provider.tf
check "namespace propio del lab" grep -Eq '^resource[[:space:]]+"kubernetes_namespace_v1"[[:space:]]+"lab"' namespace.tf
check "prevent_destroy en el lifecycle" grep -Eq '^[[:space:]]*prevent_destroy[[:space:]]*=[[:space:]]*true[[:space:]]*$' namespace.tf
check "prevent_destroy es literal (sin variables)" \
  bash -c '! grep -Eq "prevent_destroy[[:space:]]*=[[:space:]]*var\." "$1/namespace.tf"' _ "$IAC"
check "label de propiedad" grep -Fq "\"taskflow.lab/owner\"           = var.owner" namespace.tf
check "bloque de cluster con local-exec" grep -Fq 'provisioner "local-exec"' cluster.tf
check "cluster desactivado por defecto" grep -Eq '^[[:space:]]*default[[:space:]]*=[[:space:]]*false$' variables.tf
check "tfvars fija crear_cluster = false" grep -Eq '^crear_cluster[[:space:]]*=[[:space:]]*false$' terraform.tfvars
check "referencia al binario kind en el ejemplo" grep -Fq 'kind create cluster' cluster.tf
check "data source con for_each" grep -Eq '^data[[:space:]]+"kubernetes_namespace_v1"[[:space:]]+"reutilizados"' reuse.tf
check "for_each sobre la lista de reuso" grep -Fq 'for_each = toset(var.namespaces_reutilizados)' reuse.tf
check "namespaces reusados por defecto" \
  bash -c 'grep -Fq "\"monitoring\", \"taskflow-lab\"" "$1/variables.tf"' _ "$IAC"
check "output de reuso" grep -Fq 'output "namespaces_reutilizados"' outputs.tf
check "estado ignorado por git" grep -Fq '*.tfstate' .gitignore

if sed 's/#.*//' ./*.tf ./*.tfvars | grep -qE 'kubectl[[:space:]]+delete|terraform[[:space:]]+destroy'; then
  printf '    \033[31mFALLA:\033[0m la configuración contiene destrucción\n'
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
check "lock file con kubernetes y null" \
  bash -c 'grep -q "hashicorp/kubernetes" "$1/.terraform.lock.hcl" && grep -q "hashicorp/null" "$1/.terraform.lock.hcl"' _ "$IAC"
validate_out="$("$TF_BIN" validate -no-color 2>&1)" || { printf '%s\n' "$validate_out"; die "terraform validate falló"; }
check "validate sin errores ni warnings" \
  bash -c 'grep -q "Success! The configuration is valid." <<<"$1" && ! grep -qi "Warning" <<<"$1"' _ "$validate_out"
printf '%s\n' "$validate_out" | sed 's/^/    /'

step "Paso 3 — plan: sólo el namespace, el cluster no aparece"
plan_log="$WORK_DIR/state/plan.log"
EN_ESTADO="0"
"$TF_BIN" state list 2>/dev/null | grep -Fxq 'kubernetes_namespace_v1.lab' && EN_ESTADO="1"
set +e
"$TF_BIN" plan -no-color -detailed-exitcode -out=tfplan >"$plan_log" 2>&1
plan_rc=$?
set -e
check "el plan NO incluye el bloque del cluster" \
  bash -c '! grep -q "null_resource.cluster_k3d" "$1"' _ "$plan_log"
if [[ "$EN_ESTADO" == "1" ]]; then
  # Ya aplicado en una corrida anterior: el plan no debe proponer nada.
  check "plan devuelve 0 (sin cambios)" test "$plan_rc" -eq 0
  check "plan informa No changes" grep -q 'No changes' "$plan_log"
else
  check "plan devuelve 2 (hay cambios)" test "$plan_rc" -eq 2
  check "plan informa 1 to add" grep -Fq 'Plan: 1 to add, 0 to change, 0 to destroy.' "$plan_log"
  check "el plan propone crear el namespace del lab" grep -Fq 'kubernetes_namespace_v1.lab' "$plan_log"
  check "outputs muestran el reuso de monitoring" grep -Fq 'monitoring   = "monitoring"' "$plan_log"
  check "outputs muestran el reuso de taskflow-lab" grep -Fq 'taskflow-lab = "taskflow-lab"' "$plan_log"
fi
grep -E 'Plan:|No changes' "$plan_log" | sed 's/^/    /' || true

step "Paso 4 — apply real del namespace del lab"
# Si el namespace existe en el cluster pero su estado se perdió (p. ej. porque
# el escenario se regeneró), se importa antes de aplicar para no chocar con un
# objeto que ya está creado.
if kubectl get namespace "$NS_LAB" >/dev/null 2>&1 \
   && ! "$TF_BIN" state list 2>/dev/null | grep -Fxq 'kubernetes_namespace_v1.lab'; then
  warn "el namespace existe pero no está en el estado: se importa"
  "$TF_BIN" import -no-color kubernetes_namespace_v1.lab "$NS_LAB" >/dev/null \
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

step "Paso 5 — estado y objeto real en el cluster"
state_list="$("$TF_BIN" state list)"
printf '%s\n' "$state_list" | sed 's/^/    /'
check "el estado contiene el namespace del lab" grep -Fxq 'kubernetes_namespace_v1.lab' <<<"$state_list"
managed_count="$(grep -cv '^data\.' <<<"$state_list" || true)"
check "sólo UN recurso gestionado (los data source no cuentan)" test "$managed_count" -eq 1
check "los namespaces reusados sólo aparecen como data source" \
  bash -c 'grep -q "^data.kubernetes_namespace_v1.reutilizados" <<<"$1" && ! grep -q "^kubernetes_namespace_v1.reutilizados" <<<"$1"' _ "$state_list"

ns_json="$(kubectl get namespace "$NS_LAB" -o json)"
python3 - "$ns_json" "$OWNER_LABEL" <<'PY'
import json
import sys

namespace = json.loads(sys.argv[1])
owner = sys.argv[2]
metadata = namespace["metadata"]
labels = metadata.get("labels", {})
annotations = metadata.get("annotations", {})

assert namespace["status"]["phase"] == "Active"
assert labels.get("app.kubernetes.io/managed-by") == "terraform"
assert labels.get("taskflow.lab/owner") == owner
assert labels.get("taskflow.lab/protected") == "true"
assert annotations.get("taskflow.lab/created-by") == "terraform-prevent-destroy-demo"
print("    OK: namespace Active con labels de propiedad y protección")
PY
ok "namespace $NS_LAB creado con sus labels"

step "Paso 6 — prevent_destroy bloquea la destrucción"
destroy_log="$WORK_DIR/state/destroy-attempt.log"
set +e
"$TF_BIN" destroy -auto-approve -input=false -no-color >"$destroy_log" 2>&1
destroy_rc=$?
set -e
sed 's/^/    /' "$destroy_log" | tail -12
check "terraform destroy devuelve error (distinto de 0)" test "$destroy_rc" -ne 0
check "el error menciona prevent_destroy" grep -Fq 'has lifecycle.prevent_destroy set' "$destroy_log"
check "el namespace sigue existiendo tras el intento" \
  bash -c 'kubectl get namespace '"$NS_LAB"' >/dev/null 2>&1' _
check "el estado sigue gestionando el namespace" \
  bash -c 'terraform state list | grep -Fxq "kubernetes_namespace_v1.lab"' _

step "Paso 7 — idempotencia del apply"
rerun_log="$WORK_DIR/state/apply-rerun.log"
"$TF_BIN" apply -auto-approve -input=false -no-color >"$rerun_log" 2>&1 \
  || { sed 's/^/    /' "$rerun_log"; die "el segundo apply falló"; }
check "el segundo apply no tiene cambios" grep -q 'No changes' "$rerun_log"
grep -E 'No changes|Your infrastructure matches' "$rerun_log" | sed 's/^/    /'

step "Paso 8 — reuso: sólo lectura de namespaces existentes"
outputs_json="$("$TF_BIN" output -json)"
python3 - "$outputs_json" <<'PY'
import json
import sys

outputs = json.loads(sys.argv[1])
reused = outputs["namespaces_reutilizados"]["value"]
assert reused == {"monitoring": "monitoring", "taskflow-lab": "taskflow-lab"}, reused
assert outputs["namespace_creado"]["value"] == "taskflow-iac-lab"
assert outputs["cluster_creado_por_iac"]["value"] is False
print("    OK: reusados", sorted(reused), "| cluster creado por iac:", outputs["cluster_creado_por_iac"]["value"])
PY
for ns in monitoring taskflow-lab; do
  check "$ns sigue Active y gestionado fuera de Terraform" \
    bash -c 'kubectl get namespace "'"$ns"'" -o jsonpath="{.status.phase}" 2>/dev/null | grep Active >/dev/null' _
done
check "monitoring NO está en el estado como recurso" \
  bash -c '! terraform state list | grep "kubernetes_namespace_v1.monitoring" >/dev/null' _

step "Paso 9 — aislamiento: sólo se agregó el namespace del lab"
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

step "Paso 10 — guardas de seguridad"
check "sin comandos de destrucción en los .tf" \
  bash -c '! sed "s/#.*//" "$1"/*.tf "$1"/*.tfvars | grep -qE "kubectl[[:space:]]+delete|terraform[[:space:]]+destroy"' _ "$IAC"
check "kubeconfig referenciado, no copiado al escenario" \
  bash -c '! grep -Rqs "BEGIN.*PRIVATE KEY" "$1"' _ "$WORK_DIR"
check "el estado y el plan no se versionan" \
  bash -c 'grep -q "\*.tfstate" "$1/.gitignore" && grep -q "^tfplan$" "$1/.gitignore"' _ "$IAC"

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "cluster en plan, prevent_destroy activo, apply idempotente y reuso sólo lectura"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
