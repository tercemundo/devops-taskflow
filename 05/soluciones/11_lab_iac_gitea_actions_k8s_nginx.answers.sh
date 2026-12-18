#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 11 (05_iac): Pipeline IaC k8s nginx en Gitea Actions
# Verifica que el repo exista en Gitea, que el workflow tenga la estructura
# correcta, que el pipeline corra en verde (k8s namespace + nginx + mensaje),
# y que el cleanup borre todo. Modo live por defecto (requiere Gitea + k3d).
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/11_lab_iac_gitea_actions_k8s_nginx.sh"
WORK_DIR="/tmp/lab-infra-tf-k8s-nginx"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-k8s-nginx"
OWNER="11_lab_iac_gitea_actions_k8s_nginx"
REPO_NAME="iac-k8s-nginx"
ENV_FILE="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
WF_FILE="$WORK_DIR/.gitea/workflows/iac-k8s-nginx.yml"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"
[[ ! -L "$WORK_DIR" || ! -e "$WORK_DIR" ]] || die "$WORK_DIR no puede ser un enlace simbólico"

fail=0
check() {
  local desc="$1"; shift
  if "$@"; then ok "$desc"; else printf '    \033[31mFALLA:\033[0m %s\n' "$desc"; fail=1; fi
}

# Cargar entorno Gitea
[[ -f "$ENV_FILE" && -r "$ENV_FILE" ]] || die "falta $ENV_FILE (¿corriste 04/scripts/00_setup_gitea_local.sh?)"
set -a; source "$ENV_FILE"; set +a
[[ -n "${GITEA_TOKEN:-}" ]] || die "falta GITEA_TOKEN en $ENV_FILE"
API="${GITEA_LOCAL_URL%/}/api/v1"
AUTH="Authorization: token ${GITEA_TOKEN}"
CT="Content-Type: application/json"

# Verificar k3d
export PATH="/home/devops/devops-taskflow-tools/bin:$PATH"
kubectl cluster-info >/dev/null 2>&1 || die "clúster k3d no accesible"

# 0. Toolchain mínima en el host
step "Paso 0 — toolchain del host, Gitea y k3d"
for c in git curl python3 ssh-keygen kubectl; do check "host tiene $c" command -v "$c"; done
curl -fsS -m 4 "$GITEA_LOCAL_URL/api/healthz" >/dev/null && ok "Gitea responde en $GITEA_LOCAL_URL" || die "Gitea no responde"

# 1. Generar escenario si no existe
step "Paso 1 — escenario y repo en Gitea"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WF_FILE" ]]; then
  warn "escenario ausente; ejecutando generador local"
  bash "$GENERATOR" >/dev/null
fi
[[ -f "$WORK_DIR/.taskflow-lab-owner" ]] && check "marca de propiedad en escenario" grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner"

# Repo en Gitea
code=$(curl -sS -o /dev/null -w '%{http_code}' -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME")
if [[ "$code" == "404" ]]; then
  warn "repo no existe en Gitea; creándolo"
  code=$(curl -sS -o /dev/null -w '%{http_code}' -H "$AUTH" -H "$CT" \
    -d "{\"name\":\"$REPO_NAME\",\"private\":true,\"auto_init\":true,\"default_branch\":\"main\",\"description\":\"lab=$OWNER\"}" \
    "$API/user/repos")
  [[ "$code" =~ ^(201|409|422)$ ]] || die "no se pudo crear repo (HTTP $code)"
  curl -sS -X PATCH -H "$AUTH" -H "$CT" -d '{"has_actions":true}' "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME" -o /dev/null
elif [[ "$code" == "200" ]]; then
  desc=$(curl -sS -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("description",""))')
  [[ "$desc" == "lab=$OWNER" ]] || die "repo $REPO_NAME existe pero no es de este lab (description=$desc)"
  ok "repo $REPO_NAME ya existe y es de este lab"
else
  die "error consultando repo (HTTP $code)"
fi

# Push
cd "$WORK_DIR"
git add -A
git -c user.email=lab@taskflow.invalid -c user.name="TaskFlow Lab 11" commit -qm "lab 11 sync" 2>/dev/null || true
git push -q --force "http://$GITEA_REPO_OWNER:$GITEA_TOKEN@localhost:3000/$GITEA_REPO_OWNER/$REPO_NAME.git" main 2>/dev/null
check "push al repo remoto" test $? -eq 0

# 2. Verificar estructura del workflow
step "Paso 2 — estructura del workflow (YAML estático)"
python3 - "$WF_FILE" <<'PY'
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text(encoding="utf-8")
required = [
    "on:\n  workflow_dispatch:",
    "permissions:\n  contents: read",
    "concurrency:",
    "runs-on: ubuntu-latest",
    'uses: builtin:checkout',
    'label=lab=$LAB_OWNER',
    'terraform_${TF_VERSION}_linux_amd64.zip',
    'python3 -m venv',
    'ansible-core',
    'kubernetes.core',
    'community.kubernetes',
    'terraform -chdir=iac init',
    'terraform -chdir=iac validate',
    'terraform -chdir=iac plan',
    'terraform -chdir=iac apply',
    'bash bin/propagar.sh',
    'ansible-playbook',
    'hola mundo desde iac con cicd',
    'if: always()',
    'terraform -chdir=iac destroy',
    'kubectl delete',
]
# kubectl exec está en el playbook, no en el workflow
playbook = Path("/tmp/lab-infra-tf-k8s-nginx/ansible/playbook.yml").read_text(encoding="utf-8")
if "kubectl exec" not in playbook:
    raise SystemExit("FALTA: kubectl exec en playbook")
for r in required:
    if r not in text:
        raise SystemExit(f"FALTA: {r}")
print("  Todas las secciones requeridas presentes")
PY
check "workflow tiene todas las secciones requeridas" true

# NO triggers automáticos
check "workflow NO tiene push trigger" bash -c '! grep -q "push:" "$WF_FILE"'
check "workflow NO tiene pull_request trigger" bash -c '! grep -q "pull_request:" "$WF_FILE"'

# 3. Disparar el pipeline y esperar
step "Paso 3 — ejecutar pipeline (workflow_dispatch)"
resp=$(curl -sS -X POST -H "$AUTH" -H "$CT" -d '{"ref":"refs/heads/main"}' \
  "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME/actions/workflows/iac-k8s-nginx.yml/dispatches?return_run_details=true")
run_id=$(python3 -c 'import json,sys; print(json.load(sys.stdin).get("workflow_run_id",""))' <<<"$resp")
[[ -n "$run_id" ]] || die "no se obtuvo run_id"
echo "  run_id=$run_id"

for i in $(seq 1 80); do
  read -r st concl <<<"$(curl -sS -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME/actions/runs/$run_id" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("status",""), d.get("conclusion",""))')"
  printf '  [%02d] %s %s\n' "$i" "$st" "$concl"
  [[ "$st" == "completed" ]] && break
  sleep 10
done
[[ "$st" == "completed" ]] || die "timeout esperando el pipeline"
[[ "$concl" == "success" ]] || die "pipeline terminó con conclusion=$concl"
check "pipeline terminó en success" true

# 4. Verificar logs del pipeline
step "Paso 4 — verificar contenido de la corrida"
curl -sS -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME/actions/runs/$run_id/jobs" > /tmp/opencode/ans-jobs.json
job_id=$(python3 -c 'import json; d=json.load(open("/tmp/opencode/ans-jobs.json")); print(d["jobs"][0]["id"])')
curl -sS -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME/actions/jobs/$job_id/logs" -o /tmp/opencode/ans-logs.txt

check "terraform init/validate/plan salió en logs" grep -q "Terraform has been successfully initialized" /tmp/opencode/ans-logs.txt
check "terraform apply creó namespace + nginx" grep -q "Apply complete! Resources:" /tmp/opencode/ans-logs.txt
check "namespace creado con label" grep -q "iac-nginx-lab" /tmp/opencode/ans-logs.txt
check "deployment nginx creado" grep -q "nginx-iac" /tmp/opencode/ans-logs.txt
check "service NodePort 30080 creado" grep -q "30080" /tmp/opencode/ans-logs.txt
check "bin/propagar.sh exportó TF_VAR_" grep -q "Variables propagadas para Ansible" /tmp/opencode/ans-logs.txt
check "ansible esperó Deployment ready" grep -q "Esperar a que el Deployment esté listo" /tmp/opencode/ans-logs.txt
check "ansible copió index.html via kubectl exec" grep -q "kubectl.*exec.*index.html" /tmp/opencode/ans-logs.txt
check "ansible verificó mensaje servido" grep -q "hola mundo desde iac con cicd" /tmp/opencode/ans-logs.txt
check "verify mensaje dentro del pod pasó" grep -q "Mensaje confirmado dentro del pod" /tmp/opencode/ans-logs.txt
check "terraform destroy al final (always)" grep -q "Destroy complete! Resources:" /tmp/opencode/ans-logs.txt
check "barrido final k8s por label" grep -q "Limpieza final completada" /tmp/opencode/ans-logs.txt
check "resultado final del pipeline" grep -q "RESULTADO PIPELINE K8S NGINX COMPLETADO" /tmp/opencode/ans-logs.txt

# 5. Verificar que no hay resources fantasmas en k8s
step "Paso 5 — aislamiento (no hay resources del lab en k8s)"
ns_count=$(kubectl get ns -l lab="$OWNER" --no-headers 2>/dev/null | wc -l)
deploy_count=$(kubectl get deploy -l lab="$OWNER" --all-namespaces --no-headers 2>/dev/null | wc -l)
svc_count=$(kubectl get svc -l lab="$OWNER" --all-namespaces --no-headers 2>/dev/null | wc -l)
check "k8s sin namespaces del lab" test "$ns_count" = "0"
check "k8s sin deployments del lab" test "$deploy_count" = "0"
check "k8s sin services del lab" test "$svc_count" = "0"

# 6. Cleanup local y remoto
step "Paso 6 — cleanup (local y opt-in remoto)"
bash "$HERE/../cleanup/${OWNER}.cleanup.sh" --yes 2>&1 | tail -5 | sed 's/^/  /'
[[ ! -e "$WORK_DIR" ]] && check "escenario local borrado" true || check "escenario local borrado" false
code=$(curl -sS -o /dev/null -w '%{http_code}' -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME")
[[ "$code" == "404" ]] && check "repo remoto borrado con --yes" true || warn "repo remoto NO borrado (se conserva salvo opt-in)"

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "pipeline de IaC k8s nginx en Gitea Actions: workflow_dispatch → toolchain → plan/apply (ns+deploy+svc) → propagar → ansible (kubectl exec index.html) → verify mensaje en pod → destroy (always)"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES PASARON\n'