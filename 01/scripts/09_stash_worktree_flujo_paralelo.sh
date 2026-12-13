#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-git-stash"
REPO="$WORK_DIR/taskflow-web"

rm -rf "$WORK_DIR"
mkdir -p "$REPO"
cd "$REPO"

git init -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > app.py
"""TaskFlow API - modulo principal."""
from stats import promedio

TASKS = []


def add(task: str) -> int:
    TASKS.append(task)
    return len(TASKS)


def stats():
    return {"total": len(TASKS), "avg_duration": promedio([12, 8, 15])}
EOF

cat << 'EOF' > stats.py
"""Calculos de estadisticas."""

def promedio(valores):
    # BUG INTENCIONAL: divide por len + 1
    return sum(valores) / (len(valores) + 1)
EOF

cat << 'EOF' > test_stats.py
from stats import promedio


def test_promedio():
    assert promedio([10, 20, 30]) == 20, f"esperaba 20, obtuve {promedio([10, 20, 30])}"
EOF

cat << 'EOF' > README.md
# taskflow-web
Servicio web de ejemplo para practicar Git.
EOF

cat << 'EOF' > .gitignore
__pycache__/
*.pyc
EOF

git add .
git commit -m "feat: version inicial de taskflow-web (con bug en stats)"

# --- Trabajo en curso SIN commitear en una rama feature ---
git checkout -b feature/nuevo-dashboard

cat << 'EOF' >> app.py

def dashboard():
    """WIP: vista de dashboard (sin terminar)."""
    return {"tasks": TASKS, "view": "dashboard"}
EOF

cat << 'EOF' > config.local.yaml
# archivo local: NO debe commitearse
debug: true
EOF

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $REPO"
echo "CONSIGNA (git stash, recuperacion de trabajo y git worktree):"
echo "0. Estado inicial: git status -s"
echo "   ->  M app.py   (modificado sin commitear)"
echo "   ->  ?? config.local.yaml   (nunca trackeado)"
echo "1. Guarda TODO el trabajo en curso en un stash con mensaje, sin commitearlo:"
echo "   git stash push -u -m 'wip: dashboard en curso'"
echo "   (el -u incluye los archivos NO trackeados, sin eso config.local.yaml queda atras)"
echo "2. Comprueba que el working tree quedo limpio y que el stash existe:"
echo "   git status -s"
echo "   git stash list"
echo "3. Arregla el bug de promedio() en main usando una rama auxiliar:"
echo "   git switch main"
echo "   git switch -c hotfix/promedio"
echo "   # edita stats.py: dividí por len(valores), sin el +1"
echo "   sed -i 's/len(valores) + 1/len(valores)/' stats.py"
echo "   git commit -am 'fix(stats): corregir division del promedio'"
echo "   git switch main && git merge --no-ff hotfix/promedio -m 'Merge branch hotfix/promedio'"
echo "   python3 -m pytest -q   # o: python3 -c 'from stats import promedio; print(promedio([10,20,30]))'"
echo "4. Recupera tu trabajo en curso sobre la rama feature:"
echo "   git switch feature/nuevo-dashboard"
echo "   git stash pop"
echo "   git status -s ; git diff"
echo "5. Inspecciona el stash sin restaurarlo: git stash show -p stash@{0}"
echo "6. Necesitas preparar release/v1 SIN perder el checkout de la rama feature: worktree"
echo "   git worktree add -b release/v1 $WORK_DIR/release-v1 main"
echo "   # trabajá en $WORK_DIR/release-v1 y commiteá desde ahí"
echo "   git worktree list"
echo "================================================================="
