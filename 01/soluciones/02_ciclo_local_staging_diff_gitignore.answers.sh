#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 02: ciclo de vida, staging, diff y gitignore
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 02 · Ciclo local
#
# Uso:   bash 01/soluciones/02_ciclo_local_staging_diff_gitignore.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/02_ciclo_local_staging_diff_gitignore.sh"
WORK_DIR="/tmp/lab-git-02-ciclo-local"
REPO="$WORK_DIR/mi-app-gitea"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 1 — los tres estados en la vista corta"
git status -s
echo
echo "  ??  = untracked   M = modified   A = staged"
echo "  (src/api.py y README.md ya estaban en la staging area)"

step "Paso 2 — .gitignore"
cat << 'EOF' > .gitignore
# secretos: jamas se versionan
.env

# dependencias y artefactos de build
node_modules/
dist/

# logs basura, con una excepcion
*.log
!importante.log
EOF
echo "--- .gitignore ---"
cat .gitignore
echo "--- git check-ignore -v ---"
git check-ignore -v .env node_modules/util.js dist/bundle.js errores.log
echo "--- git status -s despues ---"
git status -s
ok "los excluidos desaparecieron del estado, importante.log sigue"

step "Paso 3 — deshacer el staging heredado con git restore --staged"
git restore --staged .
git status -s
echo "--- git diff (trabajo local sin staging) ---"
git diff
ok "restore --staged saca todo de la staging area sin perder el trabajo"

step "Paso 4 — staging selectivo y commits atomicos"
git add app.py src/api.py
echo "--- git diff --staged --stat ---"
git diff --staged --stat
git commit -q -m "feat(api): capa de endpoints y ping en app.py"
ok "feat(api)"

git add config.yml
git commit -q -m "fix(config): agregar config.yml con el puerto 8080"
ok "fix(config)"

git add README.md .gitignore importante.log
git commit -q -m "docs(readme): documentar arranque y descartar logs"
ok "docs(readme)"

step "Paso 5 — auditoria del historial"
git status -s
echo "--- git log --oneline --graph --decorate ---"
git log --oneline --graph --decorate
echo "--- git log -n 5 ---"
git log -n 5 --format='%h %s'
echo "--- git show HEAD --stat ---"
git show HEAD --stat --format='%h %s'
ok "historial legible y working tree limpio"

step "Paso 6 — el secreto nunca entro"
git ls-files
echo "--- ¿aparece .env en el indice? ---"
git ls-files --error-unmatch .env 2>/dev/null && echo "  PELIGRO: .env esta trackeado" || echo "  .env no esta trackeado (correcto)"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "existe .gitignore"                       '[[ -f .gitignore ]]'
check ".gitignore excluye .env"                 'git check-ignore -q .env'
check ".gitignore excluye node_modules/"        'git check-ignore -q node_modules/util.js'
check ".gitignore excluye dist/"                'git check-ignore -q dist/bundle.js'
check ".gitignore excluye *.log"                'git check-ignore -q errores.log'
check ".gitignore NO excluye importante.log"    '! git check-ignore -q importante.log'
check ".env jamas estuvo en el indice"          '! git ls-files --error-unmatch .env 2>/dev/null'
check "node_modules/ no esta trackeado"         '! git ls-files | grep -q "^node_modules/"'
check "dist/ no esta trackeado"                 '! git ls-files | grep -q "^dist/"'
check "errores.log no esta trackeado"           '! git ls-files | grep -q "^errores.log$"'
check "importante.log SI esta trackeado"        'git ls-files | grep -q "^importante.log$"'
check "config.yml esta trackeado"               'git ls-files | grep -q "^config.yml$"'
check "src/api.py esta trackeado"               'git ls-files | grep -q "^src/api.py$"'
check "app.py conserva el cambio del ping"      'grep -q "def ping" app.py'
check "hay commit feat()"                       '[[ "$(git log --format=%s | grep -c "^feat(")" -ge 1 ]]'
check "hay commit fix()"                        '[[ "$(git log --format=%s | grep -c "^fix(")" -ge 1 ]]'
check "hay commit docs()"                       '[[ "$(git log --format=%s | grep -c "^docs(")" -ge 1 ]]'
check "4 commits o mas"                         '[[ "$(git rev-list --count HEAD)" -ge 4 ]]'
check "working tree limpio"                     '[[ -z "$(git status --porcelain)" ]]'
check "git diff sin cambios pendientes"         '[[ -z "$(git diff)" ]]'
check "git diff --staged sin cambios pendientes" '[[ -z "$(git diff --staged)" ]]'
check "en rama main"                            '[[ "$(git symbolic-ref --short HEAD)" == "main" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
