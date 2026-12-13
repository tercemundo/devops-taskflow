#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-git-reflog"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

git init -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

echo "SECRET_KEY=super_secreto_123" > .env.example
git add .env.example
git commit -m "chore(init): archivo base"

echo "def health(): return {'status': 'ok'}" > health.py
git add health.py
git commit -m "feat(api): agregar endpoint health"

# Simular desastre: borrar el último commit con reset --hard
git reset --hard HEAD~1

# Instalar un hook pre-commit que bloquee archivos .env reales o palabras clave privadas
cat << 'EOF' > .git/hooks/pre-commit
#!/usr/bin/env bash
if git diff --cached --name-only | grep -E '^\.env$'; then
  echo "[ERROR HOOK] No esta permitido commitear archivos .env reales!"
  exit 1
fi
if git diff --cached | grep -iE 'MARIADB_ROOT_PASSWORD=rootsecret'; then
  echo "[ERROR HOOK] Secreto en texto plano detectado!"
  exit 1
fi
EOF
chmod +x .git/hooks/pre-commit

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA:"
echo "1. El archivo 'health.py' desaparecio tras un 'git reset --hard HEAD~1'."
echo "2. Usa 'git reflog' para encontrar el hash del commit perdido y recuperalo."
echo "3. Crea un archivo '.env' con 'MARIADB_ROOT_PASSWORD=rootsecret' e intenta commitearlo."
echo "4. Comprueba que el hook pre-commit bloquea el commit."
echo "================================================================="
