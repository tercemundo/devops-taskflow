#!/usr/bin/env bash
# ============================================================================
# LAB 05 — Gitea API + gt: workflows, variables y secretos
# Prepara únicamente archivos locales. No autentica ni modifica Gitea.
# El nombre histórico del archivo se conserva; el tema ya no es GitHub CLI.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-ghcli"
EXPECTED_WORK_DIR="/tmp/lab-cicd-ghcli"
MARKER_NAME=".taskflow-lab-owner"
MARKER_VALUE="taskflow-lab05-gitea-api-v1"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada; no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# No reemplazar un directorio ajeno ni seguir symlinks en /tmp.
if [[ -L "$WORK_DIR" || ( -e "$WORK_DIR" && ! -d "$WORK_DIR" ) ]]; then
  die "la ruta existe y no es un directorio regular: $WORK_DIR"
fi
if [[ -d "$WORK_DIR" ]]; then
  [[ -O "$WORK_DIR" ]] || die "el directorio no pertenece al usuario actual: $WORK_DIR"
  if [[ -f "$WORK_DIR/$MARKER_NAME" ]]; then
    grep -Fxq "$MARKER_VALUE" "$WORK_DIR/$MARKER_NAME" \
      || die "la marca de propiedad no coincide; se preserva $WORK_DIR"
    rm -rf -- "$WORK_DIR"
  elif [[ -n "$(find "$WORK_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    die "el directorio no está vacío y no tiene marca del lab; se preserva $WORK_DIR"
  fi
fi

umask 077
mkdir -p "$WORK_DIR/.gitea/workflows" "$WORK_DIR/tests" "$WORK_DIR/state"
printf '%s\n' "$MARKER_VALUE" > "$WORK_DIR/$MARKER_NAME"
chmod 700 "$WORK_DIR" "$WORK_DIR/state"
cd "$WORK_DIR"

cat <<'EOF' > .gitea/workflows/taskflow-gitea-api.yml
name: TaskFlow Lab 05 - Gitea API y gt
run-name: lab05-${{ inputs.environment }}-${{ inputs.version }}

on:
  workflow_dispatch:
    inputs:
      environment:
        description: Entorno del despliegue simulado
        required: true
        default: lab
        type: choice
        options:
          - lab
          - staging
      version:
        description: Versión ficticia, por ejemplo 1.0.0-lab
        required: true
        default: 1.0.0-lab
        type: string

permissions:
  contents: read

concurrency:
  group: taskflow-lab05-${{ github.workflow }}-${{ inputs.environment }}
  cancel-in-progress: false

jobs:
  despliegue_simulado:
    name: Despliegue simulado sin infraestructura
    # Label local publicado por runner5-dind en taskflow-gitea-actions-net.
    runs-on: ubuntu-latest
    timeout-minutes: 5
    env:
      TASKFLOW_ENV: ${{ vars.TASKFLOW_ENV }}
      TASKFLOW_DUMMY_SECRET: ${{ secrets.TASKFLOW_DUMMY_SECRET }}
      TASKFLOW_REQUESTED_ENV: ${{ inputs.environment }}
      TASKFLOW_VERSION: ${{ inputs.version }}
    steps:
      - name: Checkout integrado del runner 5, sin descargar acciones
        uses: builtin:checkout

      - name: Validar configuración sin revelar el secreto
        shell: bash
        run: |
          set -euo pipefail
          [[ -n "${TASKFLOW_ENV:-}" ]] || {
            echo "Falta la variable TASKFLOW_ENV" >&2
            exit 1
          }
          [[ -n "${TASKFLOW_DUMMY_SECRET:-}" ]] || {
            echo "Falta el secreto ficticio TASKFLOW_DUMMY_SECRET" >&2
            exit 1
          }
          [[ "$TASKFLOW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]] || {
            echo "La versión no tiene el formato esperado" >&2
            exit 1
          }
          printf 'Configuración y versión validadas; valor secreto no mostrado.\n'

      - name: Simular el despliegue
        shell: bash
        run: |
          set -euo pipefail
          printf 'Entorno solicitado: %s\n' "$TASKFLOW_REQUESTED_ENV"
          printf 'Versión: %s\n' "$TASKFLOW_VERSION"
          printf 'Configuración no sensible: TASKFLOW_ENV=%s\n' "$TASKFLOW_ENV"
          printf 'TASKFLOW_DUMMY_SECRET: presente (valor oculto)\n'
          printf 'Despliegue simulado completado; no se modificó infraestructura.\n'
EOF

cat <<'EOF' > tests/test_workflow.sh
#!/usr/bin/env bash
# Pruebas estáticas: no necesitan token, red, gt, tea ni Gitea Actions.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKFLOW="$HERE/../.gitea/workflows/taskflow-gitea-api.yml"
TESTS=0

fail() { printf 'FALLA: %s\n' "$*" >&2; exit 1; }
check_fixed() {
  local description="$1" text="$2"
  grep -Fq -- "$text" "$WORKFLOW" || fail "$description"
  ((TESTS += 1))
}

[[ -f "$WORKFLOW" ]] || fail "no existe el workflow local"
[[ "$WORKFLOW" == */.gitea/workflows/taskflow-gitea-api.yml ]] \
  || fail "el workflow debe estar en .gitea/workflows"
((TESTS += 1))
check_fixed "debe ser manual" "workflow_dispatch:"
check_fixed "debe declarar input environment" "environment:"
check_fixed "debe declarar input version" "version:"
check_fixed "debe seleccionar el runner local" "runs-on: ubuntu-latest"
check_fixed "debe usar checkout integrado" "uses: builtin:checkout"
check_fixed "debe leer la variable" 'TASKFLOW_ENV: ${{ vars.TASKFLOW_ENV }}'
check_fixed "debe leer el secreto" 'TASKFLOW_DUMMY_SECRET: ${{ secrets.TASKFLOW_DUMMY_SECRET }}'
check_fixed "debe limitar el token" "contents: read"
check_fixed "debe usar bash estricto" "set -euo pipefail"
check_fixed "debe identificar el despliegue como simulado" \
  "Despliegue simulado completado; no se modificó infraestructura."

if grep -En '^[[:space:]]*(echo|printf).*[$][{]?TASKFLOW_DUMMY_SECRET' "$WORKFLOW"; then
  fail "un comando de salida expande el secreto"
fi
((TESTS += 1))
if grep -En '^[[:space:]]*(set[[:space:]]+-x|env([[:space:]]*\||$)|printenv.*TASKFLOW_DUMMY_SECRET)' \
  "$WORKFLOW"; then
  fail "el workflow habilita trazas o vuelca el entorno/secreto"
fi
((TESTS += 1))
if grep -Eq '^[[:space:]]+uses:[[:space:]]+((actions|https?://|self:)|\./)' "$WORKFLOW"; then
  fail "el workflow del lab 05 sólo necesita builtin:checkout"
fi
((TESTS += 1))

printf 'OK: %s comprobaciones estáticas; no se imprimió ningún secreto.\n' "$TESTS"
EOF
chmod +x tests/test_workflow.sh

cat <<'EOF' > .actionlint.yml
# actionlint es GitHub-aware; declará el label real de runner5-dind.
self-hosted-runner:
  labels:
    - gitea:3000
EOF

cat <<'EOF' > comandos-gitea-gt-ejemplo.sh
#!/usr/bin/env bash
# Guía de SÓLO LECTURA DE TEXTO: este script imprime ejemplos; no los ejecuta.
set -euo pipefail
cat <<'COMANDOS'
# Cargá las credenciales sin echo, set -x ni --show-token.
set -a
source /home/devops/devops-taskflow-tools/gitea-runtime/gitea.env
set +a
GITEA_LOCAL_URL="${GITEA_LOCAL_URL:-http://localhost:3000}"
export GITEA_CLI_HOST="$GITEA_LOCAL_URL"
: "${GITEA_TOKEN:?Falta GITEA_TOKEN}"
API="${GITEA_LOCAL_URL%/}/api/v1"
AUTH="Authorization: token ${GITEA_TOKEN}"

# gt es la CLI oficial. --host explícito evita que GITEA_INSTANCE_URL apunte
# accidentalmente a http://gitea:3000 (nombre DNS interno de los contenedores).
# GITEA_CLI_HOST también debe coincidir con el host asociado al PAT. La
# autenticación por entorno no persiste el token ni depende de un login previo.
gt --host "$GITEA_LOCAL_URL" auth status
gt --host "$GITEA_LOCAL_URL" repo list
# Lectura admin opcional: comprobá runner5-dind online, sin registrar runners.
gt --host "$GITEA_LOCAL_URL" runner list --global

# Autenticación y repos con curl; el token viaja en header, nunca en la URL.
curl --fail --silent --show-error -H "$AUTH" "$API/user"
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05"

# Actions, workflows, runs, variables y secretos se practican con API/curl.
# No se presupone que la versión instalada de gt cubra esos subcomandos.
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/workflows"
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/runs?event=workflow_dispatch"
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/runs/RUN_ID/jobs"

# Variable ficticia TASKFLOW_ENV=lab (POST crea; PUT actualiza una existente).
curl --fail --silent --show-error -X POST -H "$AUTH" \
  -H 'Content-Type: application/json' \
  --data-binary '{"description":"Lab 05 ficticio","value":"lab"}' \
  "$API/repos/OWNER/taskflow-cicd-05/actions/variables/TASKFLOW_ENV"
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/variables"

# Secreto ficticio: lectura oculta, JSON 0600 y borrado inmediato del payload.
# Nunca pongas el valor en argv, echo, logs ni en la URL.
umask 077
read -r -s -p 'Valor ficticio para TASKFLOW_DUMMY_SECRET: ' LAB_DUMMY
printf '\n'
export LAB_DUMMY
SECRET_PAYLOAD="$(mktemp /tmp/lab-cicd-ghcli/state/secret.XXXXXX.json)"
python3 - "$SECRET_PAYLOAD" <<'PY'
import json
import os
import sys

with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({"data": os.environ["LAB_DUMMY"], "description": "Lab 05 ficticio"}, stream)
PY
curl --fail --silent --show-error -X PUT -H "$AUTH" \
  -H 'Content-Type: application/json' --data-binary "@$SECRET_PAYLOAD" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/secrets/TASKFLOW_DUMMY_SECRET"
rm -f -- "$SECRET_PAYLOAD"
unset LAB_DUMMY
# La lista contiene nombres/metadatos, no valores de secretos.
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/secrets"

# Dispatch y observación por ID; este lab no descarga ni vuelca logs.
curl --fail --silent --show-error -X POST -H "$AUTH" \
  -H 'Content-Type: application/json' \
  --data-binary '{"ref":"refs/heads/main","inputs":{"environment":"lab","version":"1.0.0-lab"}}' \
  "$API/repos/OWNER/taskflow-cicd-05/actions/workflows/taskflow-gitea-api.yml/dispatches?return_run_details=true"
curl --fail --silent --show-error -H "$AUTH" \
  "$API/repos/OWNER/taskflow-cicd-05/actions/runs/RUN_ID"
COMANDOS
EOF
chmod +x comandos-gitea-gt-ejemplo.sh

cat <<'EOF' > .gitignore
# El estado live, los payloads y cualquier log nunca deben publicarse.
state/
*.log
*.token
EOF

cat <<'EOF' > LEEME.txt
LAB 05 — Gitea API + gt, workflows, variables y secretos

El generador no ejecutó gt, no autenticó y no modificó Gitea.
gt es la CLI oficial actual; tea se menciona sólo como CLI histórica.
El workflow es un despliegue SIMULADO y nunca imprime el valor del secreto.

Prueba local:
  bash tests/test_workflow.sh
  bash -n comandos-gitea-gt-ejemplo.sh

Respuesta local:
  bash soluciones/06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh

El modo live exige guardas y crea únicamente OWNER/taskflow-cicd-05; consultá el MD.
Todos los comandos gt usan --host "$GITEA_LOCAL_URL" para no resolver gitea:3000
desde el host. No publiques state/, logs, payloads ni valores de secretos.
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Gitea API + gt, workflow_dispatch, vars y secrets):"
echo "1. Revisá .gitea/workflows/taskflow-gitea-api.yml y sus pruebas estáticas."
echo "2. Estudiá gt auth status/repo list SIEMPRE con --host \"\$GITEA_LOCAL_URL\"."
echo "3. Estudiá curl para API, workflows, runs, variables y secretos ficticios."
echo "4. La respuesta offline valida workflow/comandos; no autentica ni usa red."
echo "5. Live opt-in: crea sólo taskflow-cicd-05, configura TASKFLOW_ENV=lab y"
echo "   TASKFLOW_DUMMY_SECRET, habilita Actions y observa un run sin abrir logs."
echo "Respuesta: soluciones/06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh"
echo "Limpieza: cleanup/06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.cleanup.sh"
echo "tea es histórica; no se instala ni se usa. Nunca imprimas tokens/secretos/logs."
echo "================================================================="
