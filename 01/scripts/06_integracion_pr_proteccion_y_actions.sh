#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Ejercicio 06: integración con PR, protección de rama y Actions
# Módulo: 01 (Git y Gitea Local desde Cero) · Integración (bloques 04 + 05)
#
# Deja armado:
#   /tmp/lab-git-06-integracion/
#     proyecto/    repo con app.py, tests y el workflow .gitea/workflows/ci.yml
#     askpass.sh   helper de credenciales (jamás se imprime)
#   Gitea         taskflow/mi-app-gitea-ci (creado por API, auto_init=false)
#   Runner        taskflow-docker-01 (si estaba caído, lo levanta el setup
#                 del módulo 04, que es el que administra ese stack)
#
# main arranca SIN protección: la protege quien practica, para que vea el
# push directo rechazado antes de abrir el Pull Request.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SETUP_GITEA="$ROOT/04/scripts/00_setup_gitea_local.sh"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"

WORK_DIR="/tmp/lab-git-06-integracion"
PROYECTO="$WORK_DIR/proyecto"
ASKPASS="$WORK_DIR/askpass.sh"

GITEA_URL="http://localhost:3000"
OWNER="taskflow"
REPO_NAME="mi-app-gitea-ci"
REPO_FULL="$OWNER/$REPO_NAME"

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

command -v docker  >/dev/null 2>&1 || die "docker no está instalado"
command -v curl    >/dev/null 2>&1 || die "curl no está instalado"
command -v git     >/dev/null 2>&1 || die "git no está instalado"

# --- 1. Gitea + runner -------------------------------------------------------
runner_online() {
  curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
    "$GITEA_URL/api/v1/admin/actions/runners" 2>/dev/null \
    | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit(1)
ok = [r for r in data.get("runners", [])
      if r.get("name") == "taskflow-docker-01" and r.get("status") == "online"]
raise SystemExit(0 if ok else 1)
' 2>/dev/null
}

if ! curl -fsS "$GITEA_URL/api/healthz" >/dev/null 2>&1; then
  step "Gitea no responde: levantando el stack del curso"
  bash "$SETUP_GITEA" >/dev/null
elif ! runner_online; then
  step "El runner no está online: reutilizando el setup del módulo 04"
  bash "$SETUP_GITEA" >/dev/null
fi

[[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" ]] || die "falta el runtime: $RUNTIME_ENV"
set -a
# shellcheck source=/dev/null
source "$RUNTIME_ENV"
set +a
: "${GITEA_ADMIN_USER:?falta GITEA_ADMIN_USER}"
: "${GITEA_ADMIN_PASSWORD:?falta GITEA_ADMIN_PASSWORD}"
: "${GITEA_TOKEN:?falta GITEA_TOKEN}"

API="$GITEA_URL/api/v1"
AUTH=(-u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD")

# --- 2. directorio de trabajo ------------------------------------------------
rm -rf "$WORK_DIR"
mkdir -p "$PROYECTO/tests" "$PROYECTO/.gitea/workflows"
chmod 700 "$WORK_DIR"
cd "$PROYECTO"

git init -q -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > README.md
# mi-app-gitea-ci

Proyecto del ejercicio de integración: Pull Request, rama protegida
y CI con Gitea Actions.
EOF

cat << 'EOF' > app.py
def saludar(nombre):
    return f"hola {nombre}"


def sumar(a, b):
    return a + b
EOF

cat << 'EOF' > tests/__init__.py
EOF

cat << 'EOF' > tests/test_app.py
import unittest

from app import saludar, sumar


class TestApp(unittest.TestCase):
    def test_saludo(self):
        self.assertEqual(saludar("taskflow"), "hola taskflow")

    def test_suma(self):
        self.assertEqual(sumar(2, 3), 5)


if __name__ == "__main__":
    unittest.main()
EOF

cat << 'EOF' > .gitignore
__pycache__/
*.py[cod]
EOF

cat << 'EOF' > .gitea/workflows/ci.yml
name: taskflow-lab-01-ci

on:
  push:
  pull_request:

permissions:
  contents: read

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true

jobs:
  tests:
    name: unittest
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Descargar el repositorio sin acciones externas
        uses: builtin:checkout

      - name: Correr la suite
        shell: bash
        run: python3 -m unittest discover -v
EOF

git add -A
git commit -q -m "feat: proyecto con tests y workflow de CI"

# --- 3. helper de credenciales (jamás se imprime) ----------------------------
cat > "$ASKPASS" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  *sername*) printf '%s' "$GITEA_ADMIN_USER" ;;
  *)         printf '%s' "$GITEA_ADMIN_PASSWORD" ;;
esac
EOF
chmod 700 "$ASKPASS"

# --- 4. repositorio en Gitea -------------------------------------------------
# Idempotente: si una corrida anterior dejó el repo, se recrea (es un artefacto
# de ESTE lab).
curl -sS -o /dev/null -X DELETE "${AUTH[@]}" "$API/repos/$REPO_FULL" 2>/dev/null || true
code="$(curl -sS -o "$WORK_DIR/repo-create.json" -w '%{http_code}' "${AUTH[@]}" \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"$REPO_NAME\",\"private\":true,\"auto_init\":false,\"default_branch\":\"main\"}" \
  "$API/user/repos")"
case "$code" in
  201) ;;
  *) cat "$WORK_DIR/repo-create.json" >&2; die "no se pudo crear $REPO_FULL (HTTP $code)" ;;
esac

cat << EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
  proyecto local   : $PROYECTO   (app.py + tests + .gitea/workflows/ci.yml)
  repo en Gitea    : $REPO_FULL  ($GITEA_URL/$REPO_FULL)
  runner           : taskflow-docker-01 (ubuntu-latest / linux / lab-host)
  main arranca SIN protección de rama
  credenciales     : leidas de $RUNTIME_ENV (no se imprimen)

CONSIGNA (PR, rama protegida y CI local):
1. Verificá stack y runner:
   curl -fsS $GITEA_URL/api/healthz
   curl -fsS -u "\$GITEA_ADMIN_USER:\$GITEA_ADMIN_PASSWORD" $API/admin/actions/runners
2. Publicá main y mirá nacer el run de CI:
   cd $PROYECTO
   git remote add origin $GITEA_URL/$REPO_FULL.git
   export GIT_ASKPASS=$ASKPASS GIT_TERMINAL_PROMPT=0
   git push -u origin main
   # el workflow dispara un run; consultalo por API:
   curl -fsS "$API/repos/$REPO_FULL/actions/runs?limit=10"
3. Protegé main para que nadie pushee directo:
   curl -fsS -X POST "$API/repos/$REPO_FULL/branch_protections" \\
        -H "Authorization: token \$GITEA_TOKEN" -H 'Content-Type: application/json' \\
        -d '{"branch_name":"main","enable_push":false,"enable_pull_request":true,"require_approvals":0}'
   # probá el push directo: tiene que rechazarse
   echo 'sin proteger' >> README.md
   git commit -am "chore: intento de push directo"
   git push origin main          # -> Not allowed to push to protected branch main
   git reset --hard origin/main  # deshacemos el intento
4. Cambiá algo por rama + Pull Request:
   git switch -c feature/resta
   # agregá la función restar() en app.py
   git commit -am "feat: agrega restar"
   git push -u origin feature/resta
   curl -fsS -X POST "$API/repos/$REPO_FULL/pulls" \\
        -H "Authorization: token \$GITEA_TOKEN" -H 'Content-Type: application/json' \\
        -d '{"title":"feat: agrega restar","head":"feature/resta","base":"main"}'
   # y mergealo (Do="merge") contra /pulls/<numero>/merge
   git fetch origin && git switch main && git pull --ff-only
5. Esperá el segundo run y verificá que el historial quedó lineal.
=================================================================
EOF
