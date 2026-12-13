#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 01: fundamentos de Git y configuración
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 01 · Fundamentos
#
# Uso:   bash 01/soluciones/01_fundamentos_git_y_configuracion.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/01_fundamentos_git_y_configuracion.sh"
WORK_DIR="/tmp/lab-git-01-fundamentos"
HOME_LAB="$WORK_DIR/home"
PROYECTO="$WORK_DIR/equipo"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -d "$WORK_DIR" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi

# Antes de tocar nada: ¿existe un .gitconfig real? Se guarda su huella para
# comprobar al final que el lab no lo modificó.
REAL_HOME="$HOME"
if [[ -f "$REAL_HOME/.gitconfig" ]]; then
  REAL_HASH_BEFORE="$(sha256sum "$REAL_HOME/.gitconfig" | cut -d' ' -f1)"
else
  REAL_HASH_BEFORE="AUSENTE"
fi

# El lab entero corre con un HOME propio: `git config --global` escribe en
# $HOME_LAB/.gitconfig y jamás toca la configuración real de quien practica.
export HOME="$HOME_LAB"
export XDG_CONFIG_HOME="$HOME_LAB/.config"

step "Paso 1 — instalación y terminal"
git --version
cd "$PROYECTO"
pwd
ls -la
mkdir -p src
touch src/main.py
ok "git responde y el proyecto es navegable"

step "Paso 2 — identidad global, rama por defecto y alias"
git config --global user.name "Ana Dev"
git config --global user.email "ana@local.dev"
git config --global init.defaultBranch main
git config --global alias.tree "log --graph --decorate --all --oneline"
echo "--- \$HOME/.gitconfig ---"
cat "$HOME_LAB/.gitconfig"
ok "identidad y alias guardados en el HOME aislado"

step "Paso 3 — los tres alcances"
echo "--- --system (/etc/gitconfig) ---"
git config --system --list 2>/dev/null || echo "  (esta maquina no tiene /etc/gitconfig)"
echo "--- --global (~/.gitconfig) ---"
git config --global --list
echo "--- --local (.git/config) ---"
echo "  todavia no existe: el repositorio todavia no se inicializo"

step "Paso 4 — git init y alcance --local"
git init -b main
git config --local user.name "Ana Local"
git config --local user.email "ana-local@taskflow.local"
echo "--- .git/config ---"
cat .git/config
echo "--- git config --list --show-origin ---"
git config --list --show-origin
ok "repo inicializado en main con identidad propia del proyecto"

step "Paso 5 — commit y alias tree"
git add -A
git commit -m "docs: notas iniciales del bloque 01"
git tree
ok "alias tree dibuja el grafo"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "git instalado y respondiendo"        'git --version | grep -q "^git version"'
check "\$HOME aislado, no se tocó el real"  '[[ "$HOME" == "$HOME_LAB" ]]'
check "global: user.name = Ana Dev"         '[[ "$(git config --global --get user.name)" == "Ana Dev" ]]'
check "global: user.email"                  '[[ "$(git config --global --get user.email)" == "ana@local.dev" ]]'
check "global: init.defaultBranch = main"   '[[ "$(git config --global --get init.defaultBranch)" == "main" ]]'
check "global: alias.tree definido"         '[[ "$(git config --global --get alias.tree)" == "log --graph --decorate --all --oneline" ]]'
check "el .gitconfig vive en el HOME del lab" '[[ -f "$HOME_LAB/.gitconfig" ]]'
check "repo inicializado"                   '[[ -d .git ]]'
check "HEAD apunta a main"                  '[[ "$(git symbolic-ref --short HEAD)" == "main" ]]'
check "local: user.name = Ana Local"        '[[ "$(git config --local --get user.name)" == "Ana Local" ]]'
check "local pisa al global en este repo"   '[[ "$(git config --get user.name)" == "Ana Local" ]]'
check "existe al menos un commit"           '[[ "$(git rev-list --count HEAD)" -ge 1 ]]'
check "working tree limpio"                 '[[ -z "$(git status --porcelain)" ]]'
check "alias tree resuelve"                 'git tree | grep -q "docs: notas iniciales"'
check "--show-origin lista orígenes distintos" '[[ "$(git config --list --show-origin | awk "{print \$1}" | sort -u | wc -l)" -ge 2 ]]'

if [[ "$REAL_HASH_BEFORE" == "AUSENTE" ]]; then
  check "el .gitconfig real sigue sin existir" '[[ ! -f "$REAL_HOME/.gitconfig" ]]'
else
  check "el .gitconfig real no se modificó" \
    '[[ "$(sha256sum "$REAL_HOME/.gitconfig" | cut -d" " -f1)" == "$REAL_HASH_BEFORE" ]]'
fi

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
