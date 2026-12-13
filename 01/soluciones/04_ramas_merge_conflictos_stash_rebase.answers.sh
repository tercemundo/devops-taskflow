#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 04: ramas, merge, conflictos, stash, rebase
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 04 · Flujo paralelo
#
# Uso:   bash 01/soluciones/04_ramas_merge_conflictos_stash_rebase.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/04_ramas_merge_conflictos_stash_rebase.sh"
WORK_DIR="/tmp/lab-git-04-ramas"
REPO="$WORK_DIR/repo"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 1 — git switch, creación y renombre de ramas"
echo "--- ramas antes ---"
git branch
git switch -q -c feature/login
cat << 'EOF' > login.js
const login = () => "ok";
EOF
git add login.js
git commit -q -m "feat: agrega login"
git switch -q main
git branch -m feature/login feature/oauth
echo "--- ramas después ---"
git branch -a
ok "rama creada, saltada y renombrada con la convención feature/"

step "Paso 2 — fast-forward"
git switch -q -c feature/docs main
printf '\n## Changelog\n' >> README.md
git commit -qam "docs: describe el flujo oauth"
git switch -q main
git merge feature/docs
echo "--- el puntero avanzó, no hay commit de fusión ---"
git log --oneline --graph -n 6
echo "commits de merge hasta ahora: $(git log --merges --oneline | wc -l)"
ok "historial completamente lineal"

step "Paso 3 — three-way merge"
git switch -q -c feature/api main
echo 'module.exports = {};' > api.js
git add api.js
git commit -q -m "feat: agrega api"
git switch -q main
echo 'v1.0.0' > CHANGELOG.md
git add CHANGELOG.md
git commit -q -m "docs: changelog v1.0.0"
git merge --no-ff feature/api -m "Merge branch 'feature/api'"
git log --oneline --graph -n 8
ok "commit de fusión creado, la topología real queda a la vista"

step "Paso 4 — conflicto real en routes.js"
git switch -q -c feature/puerto main
python3 - <<'PY'
from pathlib import Path
p = Path("routes.js")
p.write_text(p.read_text().replace('  "/",\n', '  "/",\n  "/puerto",\n'))
PY
git commit -qam "feat: publica la ruta /puerto"

git switch -q main
git switch -q -c feature/salud main
python3 - <<'PY'
from pathlib import Path
p = Path("routes.js")
p.write_text(p.read_text().replace('  "/",\n', '  "/",\n  "/salud",\n'))
PY
git commit -qam "feat: publica la ruta /salud"

git switch -q main
echo "--- merge de feature/puerto: entra por fast-forward ---"
git merge feature/puerto
echo "--- merge de feature/salud: ahora sí hay conflicto ---"
set +e
git merge feature/salud
MERGE_RC=$?
set -e
echo "exit code: $MERGE_RC (distinto de 0 = conflicto, esperado)"
git status --short
echo "--- marcadores en routes.js ---"
grep -n '<<<<<<<\|=======\|>>>>>>>' routes.js

echo "--- paso 4 del protocolo: cancelar con merge --abort ---"
git merge --abort
git status --short
echo "  (volvimos al estado previo al merge)"

echo "--- se vuelve a intentar y se resuelve ---"
set +e
git merge feature/salud
set -e
python3 - <<'PY'
from pathlib import Path
Path("routes.js").write_text('''const rutas = [
  "/",
  "/puerto",
  "/salud",
];

module.exports = { rutas };
''')
PY
cat routes.js
git add routes.js
git commit -q --no-edit
git log --oneline --graph -n 6
ok "conflicto resuelto conservando AMBAS rutas"

step "Paso 5 — git stash: trabajo en curso sin commitear"
echo 'edicion en curso' >> README.md
echo 'borrador' > borrador.txt
echo "--- antes del stash ---"
git status -s
git stash -u
echo "--- después del stash ---"
git status -s
git stash list
echo "--- stash pop lo devuelve todo, incluido el untracked ---"
git stash pop
git status -s
git stash list
echo "--- un stash que se descarta ---"
echo 'wip' >> README.md
git stash push -m "wip: descartable"
git stash list
git stash drop
git stash list
git restore README.md
rm -f borrador.txt
git status -s
ok "la pila de stash quedó vacía y el árbol limpio"

step "Paso 6 — git rebase: linealizar antes del PR"
git switch -q -c feature/lint main
echo 'module.exports = {};' > lint.js
git add lint.js
git commit -q -m "feat: agrega lint"
echo '// reglas basicas' >> lint.js
git commit -qam "feat: reglas de lint"
git switch -q main
echo 'v1.1.0' >> CHANGELOG.md
git commit -qam "docs: changelog v1.1.0"
git switch -q feature/lint
git rebase main
echo "--- después del rebase: nada de commits de fusión ---"
git log --oneline --graph -n 8
echo "commits de merge en feature/lint: $(git log --merges --oneline feature/lint | wc -l)"
ok "la rama quedó reescrita sobre la punta de main"

step "Paso 7 — git cherry-pick: un commit puntual"
git switch -q main
git cherry-pick feature/lint~1
git log --oneline -3
ok "el commit llegó a main con hash nuevo"

step "Paso 8 — mantenimiento del repositorio"
echo "--- -d sólo borra ramas integradas ---"
git branch -d feature/docs
echo "--- -l intenta borrar una rama NO integrada (debe rechazar) ---"
set +e
git branch -d feature/lint
echo "exit code: $? (rechazado, como corresponde)"
set -e
git branch -D feature/lint
echo "--- git clean -fd ---"
echo 'basura' > basura.tmp
mkdir -p cache && echo 'tmp' > cache/x.tmp
git status -s
git clean -fd
git status -s
echo "--- ramas finales ---"
git branch -a
ok "repositorio limpio"

step "Estado final"
git status
git log --oneline --graph --decorate --all -n 12

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "en rama main"                          '[[ "$(git symbolic-ref --short HEAD)" == "main" ]]'
check "working tree limpio"                   '[[ -z "$(git status --porcelain)" ]]'
check "sin marcadores de conflicto"           '! grep -rq "<<<<<<<\|>>>>>>>" --exclude-dir=.git .'
check "routes.js conserva /puerto"            'grep -q "\"/puerto\"" routes.js'
check "routes.js conserva /salud"             'grep -q "\"/salud\"" routes.js'
check "existe el commit de fusión three-way"  'git log --merges --oneline | grep -q "feature/api"'
check "el fast-forward NO dejó commit de merge" '! git log --merges --oneline | grep -q "feature/docs"'
check "existe la rama feature/oauth"          'git show-ref --verify --quiet refs/heads/feature/oauth'
check "la rama feature/login fue renombrada"  '! git show-ref --verify --quiet refs/heads/feature/login'
check "login.js vive en la rama feature/oauth" 'git ls-tree --name-only feature/oauth | grep -q "^login.js$"'
check "api.js está trackeado"                 'git ls-files --error-unmatch api.js >/dev/null 2>&1'
check "CHANGELOG tiene v1.0.0"                'grep -q "v1.0.0" CHANGELOG.md'
check "CHANGELOG tiene v1.1.0"                'grep -q "v1.1.0" CHANGELOG.md'
check "la pila de stash quedó vacía"          '[[ -z "$(git stash list)" ]]'
check "el stash no dejó ediciones residuales" '[[ -z "$(git diff)" ]]'
check "lint.js entró a main por cherry-pick"  'git ls-files --error-unmatch lint.js >/dev/null 2>&1'
check "feature/lint ya no existe"             '! git show-ref --verify --quiet refs/heads/feature/lint'
check "feature/docs ya no existe"             '! git show-ref --verify --quiet refs/heads/feature/docs'
check "git clean borró basura.tmp"            '! [[ -e basura.tmp ]]'
check "git clean borró cache/"                '! [[ -e cache ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
