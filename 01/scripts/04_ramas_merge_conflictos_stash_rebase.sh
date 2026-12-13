#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Ejercicio 04: ramas, merge, conflictos, stash y rebase
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 04 · Flujo paralelo
#
# Deja armado:
#   /tmp/lab-git-04-ramas/repo
#     main con un commit base y DOS archivos que van a chocar después:
#       routes.js  (es donde van a colisionar feature/puerto y feature/salud)
#       server.js
#
# Todas las ramas las crea quien practica: el escenario sólo da el punto de
# partida, igual que en el pptx.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-git-04-ramas"
REPO="$WORK_DIR/repo"

rm -rf "$WORK_DIR"
mkdir -p "$REPO"
cd "$REPO"

git init -q -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > server.js
const http = require("http");
const { rutas } = require("./routes");

const servidor = http.createServer((req, res) => {
  res.end("hola desde taskflow");
});

servidor.listen(3000);
EOF

cat << 'EOF' > routes.js
const rutas = [
  "/",
];

module.exports = { rutas };
EOF

cat << 'EOF' > README.md
# taskflow

Rutas publicadas: ver routes.js
EOF

git add server.js routes.js README.md
git commit -q -m "feat: version inicial del servicio"

cat << EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
  repo             : $REPO
  1 commit en main con server.js, routes.js y README.md

CONSIGNA (ramas, fusiones, conflictos, stash, rebase, cherry-pick):
0. cd $REPO && git status && git log --oneline
1. Creá ramas y movete con git switch (convención feature/):
   git switch -c feature/login
   echo 'const login = () => "ok";' > login.js
   git add login.js && git commit -m "feat: agrega login"
   git switch main
   git branch -m feature/login feature/oauth     # renombrar la rama actual
   git branch -a
2. Fast-forward: main no recibió commits, el puntero avanza sin commit extra.
   git switch -c feature/docs main
   echo '## Changelog' >> README.md
   git commit -am "docs: describe el flujo oauth"
   git switch main && git merge feature/docs
   git log --oneline --graph -n 6                # historial lineal
3. Three-way: ambas ramas avanzaron, hace falta commit de fusión.
   git switch -c feature/api main
   echo 'module.exports = {};' > api.js
   git add api.js && git commit -m "feat: agrega api"
   git switch main
   echo 'v1.0.0' > CHANGELOG.md
   git add CHANGELOG.md && git commit -m "docs: changelog v1.0.0"
   git merge --no-ff feature/api -m "Merge branch 'feature/api'"
   git log --oneline --graph -n 8
4. Conflicto real en routes.js (protocolo de 4 pasos):
   git switch -c feature/puerto main
   # insertá '  "/puerto",' despues de la linea '  "/",' en routes.js
   git commit -am "feat: publica la ruta /puerto"
   git switch main
   git switch -c feature/salud main
   # insertá '  "/salud",' en el mismo lugar de routes.js
   git commit -am "feat: publica la ruta /salud"
   git switch main
   git merge feature/puerto                      # entra por fast-forward
   git merge feature/salud                       # -> CONFLICTO
   git status
   git merge --abort                             # paso 4: cancelar si dudas
   git merge feature/salud                       # ahora sí, se resuelve
   # editá routes.js quitando <<< === >>> y dejando AMBAS rutas
   git add routes.js && git commit --no-edit
5. Stash: guardá trabajo en curso sin commitear.
   echo 'edicion en curso' >> README.md
   echo 'borrador' > borrador.txt
   git stash -u && git status -s && git stash list
   git stash pop  && git status -s && git stash list
   echo 'wip' >> README.md
   git stash push -m "wip: descartable"
   git stash drop && git stash list
   git restore README.md && rm -f borrador.txt
6. Rebase: limpia la rama antes del PR (nunca de main publicada).
   git switch -c feature/lint main
   echo 'module.exports = {};' > lint.js
   git add lint.js && git commit -m "feat: agrega lint"
   echo '// reglas basicas' >> lint.js && git commit -am "feat: reglas de lint"
   git switch main && echo 'v1.1.0' >> CHANGELOG.md && git commit -am "docs: changelog v1.1.0"
   git switch feature/lint && git rebase main
   git log --oneline --graph -n 8                # lineal, sin commits de merge
7. Cherry-pick: traer SOLO un commit puntual a main.
   git switch main
   git cherry-pick feature/lint~1
   git log --oneline -3
8. Mantenimiento:
   git branch -d feature/docs                    # integrada, borrado seguro
   git branch -D feature/lint                    # experimento descartado
   echo 'basura' > basura.tmp && mkdir -p cache
   git clean -fd
   git branch -a && git status
=================================================================
EOF
