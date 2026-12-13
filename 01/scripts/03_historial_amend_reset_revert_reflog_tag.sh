#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Ejercicio 03: amend, restore, reset, revert, reflog y tags
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 03 · Historial y rescate
#
# Deja armado:
#   /tmp/lab-git-03-historial/repo
#     c1 feat: servidor inicial
#     c2 docs: documenta endpoints
#     c3 feat: cambia el puerto a 8080   <- cambio malo, hay que revertirlo
#     c4 fix: valida puerro Gitea        <- MENSAJE CON TYPO, es HEAD; se
#                                           olvidó de versionar config.yml
#     suciedad de trabajo:
#       docs.md      modificado, sin staging   -> git restore
#       config.yml   sin trackear              -> git commit --amend
#
# El revert apunta a c3 (puerto 3000 -> 8080). c4 toca otras líneas de
# server.js, así que el revert entra limpio.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-git-03-historial"
REPO="$WORK_DIR/repo"

rm -rf "$WORK_DIR"
mkdir -p "$REPO"
cd "$REPO"

git init -q -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > server.js
const http = require("http");

const puerto = 3000;

const servidor = http.createServer((req, res) => {
  res.end("hola desde taskflow");
});

servidor.listen(puerto);
EOF

cat << 'EOF' > README.md
# taskflow
EOF

git add server.js README.md
git commit -q -m "feat: servidor inicial"

cat << 'EOF' > docs.md
# Endpoints

- `GET /`     saludo
EOF
git add docs.md
git commit -q -m "docs: documenta endpoints"

# --- c3: cambio que hay que deshacer (puerto 3000 -> 8080) ---
sed -i 's/^const puerto = 3000;$/const puerto = 8080;/' server.js
git commit -qam "feat: cambia el puerto del servicio a 8080"

# --- c4: mensaje con typo + config.yml olvidado (es HEAD) ---
cat << 'EOF' >> server.js

if (!Number.isInteger(puerto)) {
  throw new Error("puerto invalido");
}
EOF
git commit -qam "fix: valida puerro Gitea"

# --- suciedad de trabajo que tiene que ordenar quien practica ---
cat << 'EOF' >> docs.md

- `GET /health`  estado del servicio (sin documentar todavia)
EOF
# ^ modificado y SIN staging

cat << 'EOF' > config.yml
servicio:
  puerto: 3000
  entorno: local
EOF
# ^ olvidado: nunca se agregó al indice

cat << EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
  repo             : $REPO

CONSIGNA (enmendar, restaurar, rebobinar, revertir, rescatar y etiquetar):
1. Entra al repo y mirá el estado y el historial:
   cd $REPO
   git status -s ; git log --oneline
2. Enmendá el último commit: primero el archivo olvidado, después el typo.
   git add config.yml
   git commit --amend --no-edit        # incorpora config.yml
   git commit --amend -m "fix: valida puerto Gitea"   # arregla el mensaje
3. Restaurá archivos sin perder código:
   git add docs.md
   git restore --staged docs.md        # sale del staging, conserva la edicion
   git status -s                       # " M docs.md"
   git restore docs.md                 # ahora si, descarta la edicion
4. Los tres modos de reset (en una rama de practica):
   git switch -c practica-reset
   echo uno > temporal.txt   && git add temporal.txt && git commit -m "chore: temporal uno"
   echo dos > temporal2.txt  && git add temporal2.txt && git commit -m "chore: temporal dos"
   git reset --soft HEAD~1   && git status -s     # staging conservado
   git reset HEAD~1          && git status -s     # staging limpio, archivos quedan
   git add temporal.txt temporal2.txt && git commit -m "chore: reintenta"
   echo basura >> temporal.txt
   git reset --hard HEAD~1   && git status -s     # borra commit Y ediciones
   git switch main
5. Revertí el cambio de c3 SIN reescribir historia (main ya es compartida):
   git log --oneline
   git revert --no-edit <hash de "feat: cambia el puerto del servicio a 8080">
   grep "puerto =" server.js           # tiene que volver a 3000
6. Rescatá trabajo perdido con reflog (se hace en main, todavía sin compartir):
   echo "trabajo importante" > rescate.txt
   git add rescate.txt && git commit -m "feat: trabajo que se va a perder"
   git reset --hard HEAD~1             # adios
   git reflog -n 5
   git reset --hard "HEAD@{1}"         # de vuelta
7. Etiquetá el release:
   git tag -a v1.0.0 -m "Primer release estable"
   git tag -l "v1.*"
   git cat-file -t v1.0.0              # "tag" = anotada
=================================================================
EOF
