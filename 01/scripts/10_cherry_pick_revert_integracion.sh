#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-git-cherry"
REPO="$WORK_DIR/taskflow-ranking"

rm -rf "$WORK_DIR"
mkdir -p "$REPO"
cd "$REPO"

git init -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > ranking.py
"""Calculo de ranking de tareas."""

def score(tareas):
    # BUG: ignora el peso de cada tarea
    return len(tareas)
EOF

cat << 'EOF' > README.md
# taskflow-ranking
EOF

git add .
git commit -m "feat: motor de ranking base"

# --- Rama de fix con DOS commits (solo interesa el primero) ---
git switch -c fix/ranking
cat << 'EOF' > ranking.py
"""Calculo de ranking de tareas."""

def score(tareas):
    # FIX: pondera cada tarea por su peso (default 1)
    return sum(t.get("peso", 1) for t in tareas)
EOF
git commit -am "fix(ranking): ponderar tareas por peso"

mkdir -p docs
cat << 'EOF' > docs/ranking.md
# Documentacion del ranking
Esta documentacion todavia no deberia ir a produccion.
EOF
git add docs/ranking.md
git commit -m "docs: agregar documentacion del ranking (todavia no va)"

# --- Commit problematico en main (hay que revertirlo) ---
git switch main
cat << 'EOF' > notifier.py
"""Notificador de tareas."""

# MAL: credencial hardcodeada que no debio entrar en el historial
API_TOKEN = "ghp_token_que_no_debio_commitearse"


def notify(user, msg):
    return f"-> {user}: {msg}"
EOF
git add notifier.py
git commit -m "feat: agregar notificador (incluye credencial por accidente)"

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $REPO"
echo "CONSIGNA (cherry-pick, revert y por que NO usar reset en main):"
echo "1. Mira el historial de las dos ramas:"
echo "   git log --oneline --graph --all"
echo "2. Trae SOLO el commit 'fix(ranking)' de la rama fix/ranking a main, sin mergear"
echo "   toda la rama (el commit de docs NO debe pasar a main):"
echo "   FIX=\$(git rev-list --reverse fix/ranking ^main | head -1)"
echo "   git cherry-pick \$FIX"
echo "3. Verifica que docs/ranking.md NO existe en main y que ranking.py si cambio:"
echo "   ls docs 2>/dev/null || echo 'docs no existe (correcto)'"
echo "   git show --stat HEAD"
echo "4. El commit 'feat: agregar notificador' introdujo una credencial: hay que DESHACERLO"
echo "   de forma publica. Usá revert (NO reset --hard, porque main ya se puede haber"
echo "   compartido con el equipo):"
echo "   BAD=\$(git log --format=%H --grep='notificador' -1)"
echo "   git revert --no-edit \$BAD"
echo "5. Confirmá: el token sigue presente en el historial (por eso se ROTAN las credenciales),"
echo "   pero NO en el arbol actual:"
echo "   git log -p --oneline | grep -c ghp_"
echo "   grep -R ghp_ . --exclude-dir=.git || echo 'OK: no hay token en el working tree'"
echo "6. Historial final y estado:"
echo "   git log --oneline --graph --all"
echo "   git status"
echo "7. Bonus: revert de un MERGE se hace con: git revert -m 1 <sha-del-merge>"
echo "================================================================="
