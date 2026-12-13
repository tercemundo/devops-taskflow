#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Ejercicio 05: Gitea local, remote origin y sincronización
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 05 · Servidor Git local
#
# Deja armado:
#   /tmp/lab-git-05-gitea/
#     proyecto/    repo local con 1 commit, SIN remoto todavía
#     clave/       par ed25519 para autenticarte por SSH en Gitea
#     askpass.sh   helper que pasa las credenciales a git SIN imprimirlas
#   Gitea         taskflow/mi-app-gitea-01 (creado por API, auto_init=false)
#
# El stack de Gitea es el del curso (taskflow-gitea-server, :3000 / :2222).
# Si no está levantado, este script lo levanta con el setup del módulo 04.
#
# NUNCA imprime contraseñas ni tokens: sólo rutas y estados.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SETUP_GITEA="$ROOT/04/scripts/00_setup_gitea_local.sh"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"

WORK_DIR="/tmp/lab-git-05-gitea"
PROYECTO="$WORK_DIR/proyecto"
CLON="$WORK_DIR/clon-devB"
CLAVE="$WORK_DIR/clave/id_ed25519"
ASKPASS="$WORK_DIR/askpass.sh"
KNOWN_HOSTS="$WORK_DIR/known_hosts"

GITEA_URL="http://localhost:3000"
OWNER="taskflow"
REPO_NAME="mi-app-gitea-01"
REPO_FULL="$OWNER/$REPO_NAME"
KEY_TITLE="devops-taskflow-lab05"

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

command -v docker  >/dev/null 2>&1 || die "docker no está instalado"
command -v curl    >/dev/null 2>&1 || die "curl no está instalado"
command -v git     >/dev/null 2>&1 || die "git no está instalado"
command -v ssh-keygen >/dev/null 2>&1 || die "ssh-keygen no está instalado"

# --- 1. el stack de Gitea tiene que estar vivo -------------------------------
if ! curl -fsS "$GITEA_URL/api/healthz" >/dev/null 2>&1; then
  step "Gitea no responde: levantando el stack del curso"
  [[ -x "$SETUP_GITEA" || -f "$SETUP_GITEA" ]] || die "falta $SETUP_GITEA"
  bash "$SETUP_GITEA" >/dev/null
  curl -fsS "$GITEA_URL/api/healthz" >/dev/null 2>&1 || die "Gitea no quedó saludable"
fi
[[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" ]] || die "falta el runtime de credenciales: $RUNTIME_ENV"

set -a
# shellcheck source=/dev/null
source "$RUNTIME_ENV"
set +a
: "${GITEA_ADMIN_USER:?falta GITEA_ADMIN_USER}"
: "${GITEA_ADMIN_PASSWORD:?falta GITEA_ADMIN_PASSWORD}"
: "${GITEA_TOKEN:?falta GITEA_TOKEN}"

API="$GITEA_URL/api/v1"
AUTH=(-u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD")

# --- 2. directorio de trabajo ------------------------------------------------
rm -rf "$WORK_DIR"
mkdir -p "$PROYECTO" "$WORK_DIR/clave"
chmod 700 "$WORK_DIR" "$WORK_DIR/clave"

# --- 3. proyecto local -------------------------------------------------------
cd "$PROYECTO"
git init -q -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > README.md
# mi-app-gitea

Proyecto que se publica en el Gitea local del Bloque 05.
EOF

cat << 'EOF' > app.py
def saludar():
    return "hola desde taskflow"
EOF

git add README.md app.py
git commit -q -m "feat: proyecto inicial listo para publicar"

# --- 4. clave SSH del alumno -------------------------------------------------
ssh-keygen -q -t ed25519 -N '' -C "alumno@local" -f "$CLAVE"

# --- 5. helper de credenciales (jamás se imprime) ----------------------------
cat > "$ASKPASS" <<'EOF'
#!/usr/bin/env bash
# Pasa las credenciales del runtime a git. El valor nunca llega a la salida.
case "$1" in
  *sername*) printf '%s' "$GITEA_ADMIN_USER" ;;
  *)         printf '%s' "$GITEA_ADMIN_PASSWORD" ;;
esac
EOF
chmod 700 "$ASKPASS"

# --- 6. repositorio en Gitea -------------------------------------------------
# Idempotente: si una corrida anterior dejó el repo, se recrea (es un artefacto
# de ESTE lab, igual que el /tmp que se borra más arriba).
curl -sS -o /dev/null -X DELETE "${AUTH[@]}" "$API/repos/$REPO_FULL" 2>/dev/null || true
code="$(curl -sS -o "$WORK_DIR/repo-create.json" -w '%{http_code}' "${AUTH[@]}" \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"$REPO_NAME\",\"private\":true,\"auto_init\":false,\"default_branch\":\"main\"}" \
  "$API/user/repos")"
case "$code" in
  201) ;;
  *) cat "$WORK_DIR/repo-create.json" >&2; die "no se pudo crear $REPO_FULL (HTTP $code)" ;;
esac

cat << EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
  proyecto local   : $PROYECTO   (1 commit, sin remoto)
  clon destino     : $CLON       (lo crea el ejercicio)
  clave SSH        : $CLAVE      (alta en Gitea con el titulo $KEY_TITLE)
  repo en Gitea    : $REPO_FULL  ($GITEA_URL/$REPO_FULL)
  credenciales     : leidas de $RUNTIME_ENV (no se imprimen)

CONSIGNA (Gitea local, remote origin y sincronización diaria):
1. Verificá que el stack esté vivo:
   curl -fsS $GITEA_URL/api/healthz
   curl -fsS $GITEA_URL/api/v1/version
   docker ps --filter name=taskflow-gitea --format '{{.Names}}  {{.Status}}'
2. Autenticación: probá el token por API y registrá tu clave SSH.
   # el token sale del runtime, jamás se escribe en el historial
   curl -fsS -H "Authorization: token \$GITEA_TOKEN" $API/user
   # la clave ya está generada en clave/id_ed25519{,.pub}
   curl -fsS -X POST $API/user/keys \\
        -H "Authorization: token \$GITEA_TOKEN" \\
        -H 'Content-Type: application/json' \\
        -d "{\"title\":\"$KEY_TITLE\",\"key\":\"\$(cat $CLAVE.pub)\"}"
   ssh -i $CLAVE -o UserKnownHostsFile=$KNOWN_HOSTS \\
       -o StrictHostKeyChecking=accept-new -T -p 2222 git@localhost
3. Conectá el remoto y publicá el primer commit:
   cd $PROYECTO
   git remote add origin $GITEA_URL/$REPO_FULL.git
   git remote -v
   export GIT_ASKPASS=$ASKPASS GIT_TERMINAL_PROMPT=0
   git push -u origin main
   git branch -vv
4. Cloná desde Gitea hacia otro directorio (segundo desarrollador):
   git clone $GITEA_URL/$REPO_FULL.git $CLON
5. Flujo diario entre los dos clones:
   # en $PROYECTO: editá README.md, commit y push origin main
   # en $CLON    : git fetch origin ; git status -sb ; git branch -vv ; git pull
   # volvé a $PROYECTO con el mismo intercambio para ver ahead/behind
6. Publicá el tag del lab 03 y limpiá referencias huérfanas:
   git tag -a v1.0.0 -m "Primer release estable"
   git push origin v1.0.0
   git ls-remote --tags origin
   # creá una rama remota, borrala desde Gitea y después:
   git fetch --prune
   git branch -r
7. Verificá el tráfico por SSH también:
   GIT_SSH_COMMAND="ssh -i $CLAVE -o UserKnownHostsFile=$KNOWN_HOSTS -o StrictHostKeyChecking=accept-new" \\
     git ls-remote ssh://git@localhost:2222/$REPO_FULL.git
=================================================================
EOF
