#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-git-taskflow"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

echo "=== Inicializando escenario Git para TaskFlow ==="
git init -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > database.py
import os
from sqlalchemy import create_engine

DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(DB_URL)
EOF

git add database.py
git commit -m "feat(db): configuracion inicial de conexion MariaDB"

# Rama 1: pool_size
git checkout -b feat/db-pool
cat << 'EOF' > database.py
import os
from sqlalchemy import create_engine

DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(DB_URL, pool_size=10, max_overflow=20)
EOF
git commit -am "feat(db): agregar pool_size y max_overflow"

# Volver a main e integrar rama 1
git checkout main
git merge --no-ff feat/db-pool -m "Merge branch 'feat/db-pool'"

# Rama 2: creada desde el commit inicial (generará conflicto intencional)
git checkout -b fix/db-timeout HEAD~1
cat << 'EOF' > database.py
import os
from sqlalchemy import create_engine

DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(DB_URL, pool_recycle=3600, pool_pre_ping=True)
EOF
git commit -am "fix(db): evitar conexiones muertas con pool_pre_ping"
git commit --allow-empty -m "wip: commit basura para limpiar con rebase -i"

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA:"
echo "1. Entra en $WORK_DIR"
echo "2. Ejecuta 'git rebase main' desde la rama 'fix/db-timeout'."
echo "3. Resuelve el conflicto conservando TODOS los parametros de create_engine."
echo "4. Usa 'git rebase -i HEAD~2' para eliminar (drop) el commit 'wip:'."
echo "5. Verifica el historial limpio con: git log --oneline --graph --all"
echo "================================================================="
