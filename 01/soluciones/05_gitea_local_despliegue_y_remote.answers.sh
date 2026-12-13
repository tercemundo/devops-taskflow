#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 05: Gitea local, remote y sincronización
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 05 · Servidor Git local
#
# Uso:   bash 01/soluciones/05_gitea_local_despliegue_y_remote.answers.sh
#
# OJO: este ejercicio habla con Gitea de verdad. Las credenciales salen del
# runtime del curso y NUNCA se imprimen: la autenticación HTTP va por
# GIT_ASKPASS y la SSH por el par generado en el escenario.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/05_gitea_local_despliegue_y_remote.sh"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"

WORK_DIR="/tmp/lab-git-05-gitea"
PROYECTO="$WORK_DIR/proyecto"
CLON="$WORK_DIR/clon-devB"
CLAVE="$WORK_DIR/clave/id_ed25519"
ASKPASS="$WORK_DIR/askpass.sh"
KNOWN_HOSTS="$WORK_DIR/known_hosts"

GITEA_URL="http://localhost:3000"
OWNER="taskflow"
REPO_NAME="mi-app-gitea-01"
REPO_FULL="$OWNER/$REPO_NAME"
KEY_TITLE="devops-taskflow-lab05"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -d "$PROYECTO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi

[[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" ]] || {
  echo "ERROR: falta el runtime de credenciales: $RUNTIME_ENV" >&2; exit 1
}
set -a
# shellcheck source=/dev/null
source "$RUNTIME_ENV"
set +a

API="$GITEA_URL/api/v1"
export GIT_ASKPASS="$ASKPASS"
export GIT_TERMINAL_PROMPT=0

step "Paso 1 — el stack de Gitea está vivo"
curl -fsS "$GITEA_URL/api/healthz" | python3 -m json.tool
echo "--- /api/v1/version ---"
curl -fsS "$GITEA_URL/api/v1/version"
echo "--- contenedores ---"
docker ps --filter name=taskflow-gitea --format '  {{.Names}}  {{.Status}}  {{.Ports}}'
ok "Gitea responde en $GITEA_URL"

step "Paso 2 — token por API (sin imprimirlo) y clave SSH"
curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/user" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print("  token valido para:", d["login"], "| id:", d["id"])'

# Idempotente: si la clave ya estaba dada de alta, se reemplaza.
EXISTE="$(curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/user/keys" \
  | python3 -c "import json,sys; ks=json.load(sys.stdin); print(next((k['id'] for k in ks if k['title']=='$KEY_TITLE'), ''))")"
if [[ -n "$EXISTE" ]]; then
  curl -sS -o /dev/null -X DELETE -H "Authorization: token $GITEA_TOKEN" "$API/user/keys/$EXISTE"
  echo "  clave anterior ($KEY_TITLE) eliminada, se da de alta de nuevo"
fi
curl -fsS -X POST -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d "{\"title\":\"$KEY_TITLE\",\"key\":\"$(cat "$CLAVE.pub")\"}" \
  "$API/user/keys" \
  | python3 -c 'import json,sys; k=json.load(sys.stdin); print("  clave registrada:", k["title"], "|", k["fingerprint"][:23] + "...")'

echo "--- ssh -T -p 2222 git@localhost ---"
SSH_OUT="$(ssh -i "$CLAVE" -o IdentitiesOnly=yes \
  -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=accept-new \
  -o BatchMode=yes -p 2222 git@localhost 2>&1 || true)"
echo "$SSH_OUT"
grep -qi "successfully authenticated" <<<"$SSH_OUT" || { echo "ERROR: SSH no autenticó" >&2; exit 1; }
ok "token y clave SSH funcionan"

step "Paso 3 — conectar el remoto origin y publicar"
cd "$PROYECTO"
git remote add origin "$GITEA_URL/$REPO_FULL.git"
git remote -v
git push -u origin main
echo "--- git branch -vv (upstream y ahead/behind) ---"
git branch -vv
ok "main publicada con upstream configurado"

step "Paso 4 — clonar desde Gitea (segundo desarrollador)"
git clone "$GITEA_URL/$REPO_FULL.git" "$CLON"
cd "$CLON"
git config user.name "DevB"
git config user.email "devb@taskflow.local"
git branch -vv
ls -la
ok "clon listo en $CLON"

step "Paso 5 — flujo diario: push, fetch, pull"
echo "--- DevB avanza y publica ---"
printf '\nAgregado desde el clon de DevB.\n' >> README.md
git commit -qam "docs: nota de DevB en el README"
git push -q origin main
echo "  push OK"

echo "--- DevB se quedó atrás y trae con fetch + pull ---"
cd "$PROYECTO"
git fetch origin
git status -sb
git branch -vv
git pull --ff-only origin main
git log --oneline -3

echo "--- DevA avanza y DevB trae ---"
printf '\nAgregado desde el proyecto original.\n' >> README.md
git commit -qam "docs: nota de DevA en el README"
git push -q origin main
cd "$CLON"
git pull --ff-only origin main
git status -sb
ok "ambos clones convergieron en el mismo commit"

step "Paso 6 — publicar el tag y hacer fetch --prune"
cd "$PROYECTO"
git tag -a v1.0.0 -m "Primer release estable"
git push -q origin v1.0.0
echo "--- etiquetas en el remoto ---"
git ls-remote --tags origin

echo "--- rama remota temporal ---"
git switch -q -c feature/tmp-prune
printf 'temporal\n' > temporal.txt
git add temporal.txt
git commit -qm "chore: rama temporal para practicar prune"
git push -q origin feature/tmp-prune
git ls-remote --heads origin

echo "--- se borra desde Gitea (API) y se limpia la referencia local ---"
curl -sS -o /dev/null -w '  DELETE rama HTTP %{http_code}\n' -X DELETE \
  -H "Authorization: token $GITEA_TOKEN" \
  "$API/repos/$REPO_FULL/branches/feature/tmp-prune"
git fetch --prune
echo "--- git branch -r después del prune ---"
git branch -r
git switch -q main
git branch -D feature/tmp-prune
ok "la referencia huérfana desapareció"

step "Paso 7 — el mismo tráfico, pero por SSH"
GIT_SSH_COMMAND="ssh -i $CLAVE -o IdentitiesOnly=yes -o UserKnownHostsFile=$KNOWN_HOSTS -o StrictHostKeyChecking=accept-new" \
  git ls-remote ssh://git@localhost:2222/$REPO_FULL.git
ok "SSH responde en el 2222 y lista las refs"

step "Estado final"
git -C "$PROYECTO" status
git -C "$PROYECTO" log --oneline --graph --decorate -n 6

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "healthz de Gitea en verde"              'curl -fsS "$GITEA_URL/api/healthz" | python3 -c "import json,sys; raise SystemExit(0 if json.load(sys.stdin)[\"status\"]==\"pass\" else 1)"'
check "API responde la versión"                'curl -fsS "$GITEA_URL/api/v1/version" | grep -q "version"'
check "el contenedor del stack está corriendo" '[[ -n "$(docker ps --filter name=taskflow-gitea-server --filter status=running --format "{{.Names}}")" ]]'
check "el token da acceso al usuario taskflow" '[[ "$(curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/user" | python3 -c "import json,sys;print(json.load(sys.stdin)[\"login\"])")" == "taskflow" ]]'
check "la clave SSH quedó registrada"          'curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/user/keys" | python3 -c "import json,sys; ks=json.load(sys.stdin); raise SystemExit(0 if any(k[\"title\"]==\"$KEY_TITLE\" for k in ks) else 1)"'
check "ssh -T autenticó contra el 2222"        'grep -qi "successfully authenticated" <<<"$(ssh -i "$CLAVE" -o IdentitiesOnly=yes -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=accept-new -o BatchMode=yes -p 2222 git@localhost 2>&1 || true)"'
check "el repo existe en Gitea"                'curl -fsS -H "Authorization: token $GITEA_TOKEN" "$API/repos/$REPO_FULL" | python3 -c "import json,sys; r=json.load(sys.stdin); raise SystemExit(0 if r[\"full_name\"]==\"$REPO_FULL\" and r[\"default_branch\"]==\"main\" else 1)"'
check "origin apunta al repo del lab"          '[[ "$(git -C "$PROYECTO" remote get-url origin)" == "$GITEA_URL/$REPO_FULL.git" ]]'
check "el remoto publica refs/heads/main"      'git -C "$PROYECTO" ls-remote --heads origin | grep -q "refs/heads/main"'
check "la rama main tiene upstream"            'git -C "$PROYECTO" branch -vv | grep -q "origin/main"'
check "existe el segundo clon"                 '[[ -d "$CLON/.git" ]]'
check "ambos clones están en el mismo commit"  '[[ "$(git -C "$PROYECTO" rev-parse HEAD)" == "$(git -C "$CLON" rev-parse HEAD)" ]]'
check "el tag v1.0.0 llegó al remoto"          'git -C "$PROYECTO" ls-remote --tags origin | grep -q "refs/tags/v1.0.0"'
check "el tag es anotado en el remoto"         'git -C "$PROYECTO" ls-remote --tags origin | grep -qF "refs/tags/v1.0.0^{}"'
check "fetch --prune limpió feature/tmp-prune" '! git -C "$PROYECTO" branch -r | grep -q "feature/tmp-prune"'
check "el proyecto quedó en main"              '[[ "$(git -C "$PROYECTO" symbolic-ref --short HEAD)" == "main" ]]'
check "working tree del proyecto limpio"       '[[ -z "$(git -C "$PROYECTO" status --porcelain)" ]]'
check "working tree del clon limpio"           '[[ -z "$(git -C "$CLON" status --porcelain)" ]]'
check "el askpass no es legible para otros"    '[[ "$(stat -c %a "$ASKPASS")" == "700" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
