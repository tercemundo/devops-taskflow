#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-git-remote"
REMOTE="$WORK_DIR/project.git"
DEV_A="$WORK_DIR/devA"
DEV_B="$WORK_DIR/devB"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

# --- "Servidor" remoto: repo BARE local (funciona sin internet) ---
git init --bare -b main "$REMOTE"

# --- Desarrollador A: primer push con upstream ---
git clone "$REMOTE" "$DEV_A"
cd "$DEV_A"
git config user.name "DevA"
git config user.email "deva@taskflow.local"

cat << 'EOF' > README.md
# taskflow
EOF
git add README.md
git commit -m "feat: version inicial del proyecto"
git push -u origin main

# --- Desarrollador B: segundo clone, ya con upstream configurado ---
git clone "$REMOTE" "$DEV_B"
cd "$DEV_B"
git config user.name "DevB"
git config user.email "devb@taskflow.local"

# --- A avanza en paralelo (B no lo sabe) ---
cd "$DEV_A"
cat << 'EOF' >> README.md
Cambio de DevA.
EOF
git commit -am "feat(devA): agregar seccion de DevA al README"
git push origin main

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "  remoto (bare) : $REMOTE"
echo "  clon DevA     : $DEV_A   (ya tiene 1 commit mas que el remoto? no: ya pusheado)"
echo "  clon DevB     : $DEV_B   (queda ATRAS respecto de origin/main)"
echo ""
echo "CONSIGNA (remote, tracking, push rechazado, rebase y force-with-lease):"
echo "1. En $DEV_B revisa el estado respecto del remoto:"
echo "   git remote -v"
echo "   git branch -vv          # muestra upstream y [ahead/behind]"
echo "   git fetch origin && git status -sb"
echo "2. Trata de pushear un cambio local de DevB y observa el rechazo:"
echo "   echo 'Cambio de DevB.' >> README.md"
echo "   git commit -am 'feat(devB): agregar seccion de DevB'"
echo "   git push origin main     # -> ! [rejected] (non-fast-forward)"
echo "3. Integra lo del remoto con rebase y resuelve el conflicto en README.md:"
echo "   git pull --rebase origin main"
echo "   # editá README.md quitando los marcadores <<< === >>> y dejando AMBAS lineas"
echo "   git add README.md && git rebase --continue"
echo "   git push origin main"
echo "4. Reescribí historia local y volvé a intentar (esto es lo peligroso):"
echo "   git commit --amend --no-edit"
echo "   git push origin main          # de nuevo rechazado"
echo "   git push --force-with-lease origin main    # seguro: falla si alguien mas avanza"
echo "   # git push --force  seria el modo inseguro: pisaria commits ajenos"
echo "5. Verificá tracking resultante y el historial de ambos clones:"
echo "   git branch -vv"
echo "   git log --oneline --graph --all"
echo "   git -C $DEV_A log --oneline -3"
echo "================================================================="
