#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Ejercicio 02: ciclo de vida, staging selectivo, diff y gitignore
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 02 · Ciclo local
#
# Deja armado:
#   /tmp/lab-git-02-ciclo-local/mi-app-gitea
#     repo con 1 commit base y un "desorden" real de trabajo:
#       app.py            modificado, SIN staging        -> Modified
#       src/api.py        creado y YA agregado           -> Staged
#       README.md         agregado y vuelto a editar     -> Staged + Modified
#       config.yml        creado, sin agregar            -> Untracked
#       .env              secreto, sin agregar           -> Untracked
#       errores.log       log basura                     -> Untracked
#       importante.log    log que SI hay que conservar    -> Untracked
#       node_modules/     dependencias                   -> Untracked
#       dist/             artefactos de build            -> Untracked
#
# No crea .gitignore: eso lo escribe quien practica.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-git-02-ciclo-local"
REPO="$WORK_DIR/mi-app-gitea"

rm -rf "$WORK_DIR"
mkdir -p "$REPO/src" "$REPO/node_modules" "$REPO/dist"
cd "$REPO"

git init -q -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > README.md
# mi-app-gitea

Servicio de ejemplo del Bloque 02 del módulo 01.
EOF

cat << 'EOF' > app.py
from flask import Flask

app = Flask(__name__)

@app.get("/health")
def health():
    return {"status": "ok"}
EOF

git add README.md app.py
git commit -q -m "feat: esqueleto inicial del servicio"

# --- el desorden que tiene que ordenar quien practica ---

# Modified: editado respecto del ultimo commit, sin staging
cat << 'EOF' >> app.py

@app.get("/ping")
def ping():
    return "pong"
EOF

# Staged: creado y ya agregado
cat << 'EOF' > src/api.py
"""Capa de endpoints de la aplicacion."""

RUTAS = ["/health", "/ping"]
EOF
git add src/api.py

# Staged + Modified: agregado y despues editado otra vez
cat << 'EOF' >> README.md

Arranque: `python app.py` (puerto 8080).
EOF
git add README.md
cat << 'EOF' >> README.md

Variables: ver .gitignore, nunca se versiona .env.
EOF

# Untracked: todo lo demas
cat << 'EOF' > config.yml
servicio:
  puerto: 8080
  entorno: local
EOF

cat << 'EOF' > .env
DATABASE_URL=mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow
GITEA_TOKEN=cambiame
EOF

printf '2026-01-01 ERROR conexion rechazada\n' > errores.log
printf '2026-01-01 INFO despliegue exitoso\n' > importante.log
printf 'module.exports = {}\n' > node_modules/util.js
printf 'console.log("bundle")\n' > dist/bundle.js

cat << EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
  repo             : $REPO
  1 commit base + 9 archivos en estados distintos (ver abajo)

CONSIGNA (tres areas, estados, staging selectivo, diff y gitignore):
1. Entra al repo y mira los estados con la vista corta:
   cd $REPO
   git status -s
2. Escribi el .gitignore que excluya secretos, dependencias y artefactos,
   pero conserve importante.log:
       .env
       node_modules/
       dist/
       *.log
       !importante.log
   git check-ignore -v .env node_modules/util.js dist/bundle.js errores.log
   git status -s                      # .env y compania ya no aparecen
3. Deshace el staging heredado y mira la diferencia real:
   git restore --staged .
   git status -s
   git diff
4. Staging selectivo y commits atomicos con convencion:
   git add app.py src/api.py
   git diff --staged --stat
   git commit -m "feat(api): capa de endpoints y ping en app.py"
   git add config.yml
   git commit -m "fix(config): agregar config.yml con el puerto 8080"
   git add README.md .gitignore importante.log
   git commit -m "docs(readme): documentar arranque y descartar logs"
5. Auditoria del historial:
   git status -s                      # tiene que quedar vacio
   git log --oneline --graph --decorate
   git log -n 5
   git show HEAD --stat
6. Verifica que el secreto jamas entro:
   git ls-files                        # no puede aparecer .env
=================================================================
EOF
