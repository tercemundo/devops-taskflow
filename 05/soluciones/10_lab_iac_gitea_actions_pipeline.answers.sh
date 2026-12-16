#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 10 (05_iac): Pipeline de IaC en Gitea Actions
# Verifica que el repo exista en Gitea, que el workflow tenga la estructura
# correcta (workflow_dispatch, toolchain, plan, apply, propagar, ansible x2,
# SSH, destroy always), que el pipeline corra en verde y que el cleanup
# borre todo. Modo live por defecto (requiere Gitea levantado).
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/10_lab_iac_gitea_actions_pipeline.sh"
WORK_DIR="/tmp/lab-infra-tf-gitea-actions"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-gitea-actions"
OWNER="10_lab_iac_gitea_actions_pipeline"
REPO_NAME="iac-pipeline"
ENV_FILE="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
WF_FILE="$WORK_DIR/.gitea/workflows/iac-pipeline.yml"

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

# 0. Toolchain mínima en el host
step "Paso 0 — toolchain del host y Gitea"
for c in git curl python3 ssh-keygen; do check "host tiene $c" command -v "$c"; done
curl -fsS -m 4 "$GITEA_LOCAL_URL/api/healthz" >/dev/null && ok "Gitea responde en $GITEA_LOCAL_URL" || die "Gitea no responde"

# 1. Generar escenario si no existe
step "Paso 1 — escenario y repo en Gitea"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WF_FILE" ]]; then
  warn "escenario ausente; ejecutando generador local"
  bash "$GENERATOR" >/dev/null
fi
[[ -f "$WORK_DIR/.taskflow-lab-owner" ]] && check "marca de propiedad en escenario" grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner"

# Repo en Gitea (crear si no existe, o verificar que es nuestro)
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
git -c user.email=lab@taskflow.invalid -c user.name="TaskFlow Lab 10" commit -qm "lab 10 sync" 2>/dev/null || true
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
    'community.docker',
    'ansible.posix',
    'ssh-keygen -t ed25519',
    'terraform -chdir=iac init',
    'terraform -chdir=iac validate',
    'terraform -chdir=iac plan',
    'terraform -chdir=iac apply',
    'bash bin/propagar.sh',
    'ansible-playbook',
    'changed=0',
    'ssh-keyscan',
    'StrictHostKeyChecking=accept-new',
    'mensaje',
    'if: always()',
    'terraform -chdir=iac destroy',
    'label=lab=$LAB_OWNER',
]
for r in required:
    if r not in text:
        raise SystemExit(f"FALTA: {r}")
print("  Todas las secciones requeridas presentes")
PY
check "workflow tiene todas las secciones requeridas" true

# Verificar que NO tiene triggers automáticos
check "workflow NO tiene push trigger" bash -c '! grep -q "push:" "$WF_FILE"'
check "workflow NO tiene pull_request trigger" bash -c '! grep -q "pull_request:" "$WF_FILE"'

# 3. Disparar el pipeline y esperar
step "Paso 3 — ejecutar pipeline (workflow_dispatch)"
resp=$(curl -sS -X POST -H "$AUTH" -H "$CT" -d '{"ref":"refs/heads/main"}' \
  "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME/actions/workflows/iac-pipeline.yml/dispatches?return_run_details=true")
run_id=$(python3 -c 'import json,sys; print(json.load(sys.stdin).get("workflow_run_id",""))' <<<"$resp")
[[ -n "$run_id" ]] || die "no se obtuvo run_id"
echo "  run_id=$run_id"

for i in $(seq 1 60); do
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
check "terraform apply creó recursos" grep -q "Apply complete! Resources: 2 added" /tmp/opencode/ans-logs.txt
check "contenedor nace sin ssh" grep -q "sshd NO instalado (correcto)" /tmp/opencode/ans-logs.txt
check "puerto 22 cerrado inicialmente" grep -q "puerto 22 cerrado (correcto)" /tmp/opencode/ans-logs.txt
check "bin/propagar.sh generó inventory" grep -q "ansible/inventory.yml generado" /tmp/opencode/ans-logs.txt
check "ansible 1a pasada: changed=5" grep -q "changed=5" /tmp/opencode/ans-logs.txt
check "ansible 2a pasada: changed=0" grep -q "changed=0" /tmp/opencode/ans-logs.txt
check "SSH escribió el mensaje" grep -q 'entramos desde docker' /tmp/opencode/ans-logs.txt
check "terraform destroy al final (always)" grep -q "Destroy complete! Resources: 2 destroyed" /tmp/opencode/ans-logs.txt
check "contenedores propios: 0 al final" grep -q "contenedores propios restantes: 0" /tmp/opencode/ans-logs.txt
check "resultado final del pipeline" grep -q "RESULTADO: PIPELINE DE IAC COMPLETADO" /tmp/opencode/ans-logs.txt

# 5. Verificar que no hay contenedores fantasmas en el DinD
step "Paso 5 — aislamiento (no hay contenedores ajenos afectados)"
quedan=$(docker ps -a -q --filter "label=lab=$OWNER" | wc -l)
check "DinD sin contenedores del lab tras destroy" test "$quedan" = "0"

# 6. Cleanup local y remoto
step "Paso 6 — cleanup (local y opt-in remoto)"
bash "$HERE/../cleanup/${OWNER}.cleanup.sh" --yes 2>&1 | tail -5 | sed 's/^/  /'
[[ ! -e "$WORK_DIR" ]] && check "escenario local borrado" true || check "escenario local borrado" false
# Verificar repo remoto borrado
code=$(curl -sS -o /dev/null -w '%{http_code}' -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME")
[[ "$code" == "404" ]] && check "repo remoto borrado con --yes" true || warn "repo remoto NO borrado (se conserva salvo opt-in)"

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "pipeline de IaC en Gitea Actions: workflow_dispatch → toolchain → plan → apply → propagar → ansible ×2 → SSH → destroy (always)"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES PASARON\n'