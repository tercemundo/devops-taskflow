#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 01: conflicto en rebase + rebase interactivo
# Módulo: 01_git
#
# Uso:   bash soluciones/01_git/01_setup_conflictos_rebase.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/01_git/01_setup_conflictos_rebase.sh"
WORK_DIR="/tmp/lab-git-taskflow"
REPO="$WORK_DIR"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 0 — estado de partida"
git status -s
git log --oneline --graph --all

step "Paso 1 — rebase de fix/db-timeout sobre main (va a conflictar)"
set +e
git rebase main
REBASE_RC=$?
set -e
echo "exit code: $REBASE_RC (distinto de 0 = conflicto, esperado)"
if [[ -f database.py ]] && grep -q '<<<<<<<' database.py; then
  ok "conflictos presentes en database.py"
else
  echo "    AVISO: no aparecieron marcadores de conflicto"
fi

step "Paso 2 — resolver conservando TODOS los parámetros"
python3 - <<'PY'
from pathlib import Path
p = Path("database.py")
texto = '''import os
from sqlalchemy import create_engine

DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(
    DB_URL,
    pool_size=10,
    max_overflow=20,
    pool_recycle=3600,
    pool_pre_ping=True,
)
'''
p.write_text(texto)
PY
grep -n 'create_engine' database.py
git add database.py
GIT_EDITOR=true git rebase --continue
ok "rebase continuado y completado"

step "Paso 3 — rebase interactivo para eliminar el commit 'wip:'"
SEQ_EDITOR="/tmp/.git-taskflow-drop-wip.sh"
cat > "$SEQ_EDITOR" <<'SEQ'
#!/usr/bin/env bash
sed -i -E 's/^pick[[:space:]]+([0-9a-f]+)[[:space:]]+wip:/drop \1 wip:/' "$1"
SEQ
chmod +x "$SEQ_EDITOR"
GIT_SEQUENCE_EDITOR="$SEQ_EDITOR" git rebase -i HEAD~2
ok "commit 'wip:' eliminado"

step "Paso 4 — historial final"
git status
git log --oneline --graph --all

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "sin marcadores de conflicto"      '! grep -q "<<<<<<<\|>>>>>>>\|=======" database.py'
check "pool_size conservado"             'grep -q "pool_size=10" database.py'
check "max_overflow conservado"          'grep -q "max_overflow=20" database.py'
check "pool_recycle conservado"          'grep -q "pool_recycle=3600" database.py'
check "pool_pre_ping conservado"        'grep -q "pool_pre_ping=True" database.py'
check "NO quedó el commit wip"           '! git log --oneline --all | grep -q "wip: commit basura"'
check "sí quedó el fix de pool_pre_ping"  'git log --oneline --all | grep -q "fix(db): evitar conexiones"'
check "working tree limpio"              '[[ -z "$(git status --porcelain)" ]]'
check "en una rama, no en REBASEHEAD"    'git symbolic-ref -q HEAD >/dev/null'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
