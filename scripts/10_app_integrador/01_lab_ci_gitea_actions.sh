#!/usr/bin/env bash
# ============================================================================
# LAB 01 — CI del monorepo con Gitea Actions: tests por servicio
# Módulo: 10_app_integrador
#
# Genera en /tmp/lab-app-ci un repo git independiente con:
#   . copia de app/ (backend-api, audit-worker, frontend) tal como está en el repo
#   . un workflow .gitea/workflows/ci.yml con un job por servicio
#   . tests reales de pytest ya incluidos (vienen copiados con app/)
#
# NO hace push ni contacta Gitea: eso lo hace la answers (RUN_GITEA_LIVE=1).
# NO toca el clúster.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-app-ci"
EXPECTED_WORK_DIR="/tmp/lab-app-ci"
OWNER="01_lab_ci_gitea_actions"
REPO="/home/devops/devops-taskflow"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR existe sin marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

step "Comprobar que la app del repo está completa"
for f in \
  "$REPO/app/backend-api/main.py" \
  "$REPO/app/backend-api/requirements.txt" \
  "$REPO/app/backend-api/tests/test_api.py" \
  "$REPO/app/audit-worker/main.py" \
  "$REPO/app/audit-worker/tests/test_events.py" \
  "$REPO/app/frontend/package.json" \
  "$REPO/app/frontend/src/main.jsx"; do
  [[ -f "$f" ]] || die "falta $f (¿el proyecto del repo está incompleto?)"
done
echo "  app/ del repo completa"

step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/.gitea/workflows"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"

# Copia del monorepo sin artefactos de build ni entornos virtuales.
for svc in backend-api audit-worker frontend; do
  mkdir -p "$WORK_DIR/app/$svc"
  ( cd "$REPO/app/$svc" && tar -cf - \
      --exclude='node_modules' --exclude='dist' --exclude='.venv' \
      --exclude='__pycache__' --exclude='.pytest_cache' . ) \
    | ( cd "$WORK_DIR/app/$svc" && tar -xf - )
  echo "  app/$svc copiado"
done

step "Escribir .gitea/workflows/ci.yml (un job por servicio, en paralelo)"
cat <<'EOS' > "$WORK_DIR/.gitea/workflows/ci.yml"
name: taskflow-ci

# CI del monorepo: un job por servicio. Se dispara en push, PR y a mano.
on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true

jobs:
  backend:
    name: backend-api - pytest
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Version de Python del runner
        shell: bash
        run: python3 --version

      - name: Instalar dependencias
        shell: bash
        working-directory: app/backend-api
        run: |
          set -euo pipefail
          python3 -m venv .venv
          .venv/bin/pip install --quiet --upgrade pip
          .venv/bin/pip install --quiet -r requirements.txt

      - name: Ejecutar tests
        shell: bash
        working-directory: app/backend-api
        run: |
          set -euo pipefail
          .venv/bin/python -m pytest -q 2>&1 | tee pytest-backend.txt

      - name: Resumen del job
        if: always()
        shell: bash
        working-directory: app/backend-api
        run: |
          echo '--- resumen de pytest ---'
          tail -5 pytest-backend.txt || true

  audit:
    name: audit-worker - pytest
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Instalar dependencias
        shell: bash
        working-directory: app/audit-worker
        run: |
          set -euo pipefail
          python3 -m venv .venv
          .venv/bin/pip install --quiet --upgrade pip
          .venv/bin/pip install --quiet -r requirements.txt

      - name: Ejecutar tests
        shell: bash
        working-directory: app/audit-worker
        run: |
          set -euo pipefail
          .venv/bin/python -m pytest -q 2>&1 | tee pytest-audit.txt

      - name: Resumen del job
        if: always()
        shell: bash
        working-directory: app/audit-worker
        run: |
          echo '--- resumen de pytest ---'
          tail -5 pytest-audit.txt || true

  frontend:
    name: frontend - build
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Node disponible en el runner
        shell: bash
        run: node --version || echo 'AVISO - node no esta en este runner'

      - name: Instalar dependencias y compilar
        shell: bash
        working-directory: app/frontend
        run: |
          set -euo pipefail
          if ! command -v npm >/dev/null 2>&1; then
            echo 'node/npm no disponible: se omite el build del frontend'
            exit 0
          fi
          npm install --no-audit --no-fund
          npm run build
          test -f dist/index.html
          echo 'OK: dist/index.html generado'
EOS

step "Escribir .gitignore del escenario"
cat <<'EOS' > "$WORK_DIR/.gitignore"
node_modules/
dist/
.venv/
__pycache__/
.pytest_cache/
pytest-*.txt
EOS

step "Inicializar el repositorio git local (sin remoto todavía)"
(
  cd "$WORK_DIR"
  git init -b main >/dev/null
  git config user.name "TaskFlow Lab"
  git config user.email "taskflow-lab@localhost"
  git add -- app .gitea .gitignore
  git commit -m "feat: monorepo TaskFlow con CI por servicio" >/dev/null
)
echo "  commit inicial: $(git -C "$WORK_DIR" rev-parse --short HEAD)"

cat <<EOF

=================================================================
LAB 01 (CI) LISTO EN: $WORK_DIR
Servicios: backend-api, audit-worker, frontend
Workflow:  .gitea/workflows/ci.yml (3 jobs en paralelo)

CONSIGNA:
1. Validar la sintaxis del workflow (sin tocar el clúster):
   export PATH=/home/devops/devops-taskflow-tools/bin:\$PATH
   actionlint $WORK_DIR/.gitea/workflows/ci.yml || true
   # builtin:checkout y gitea.* son extensiones de Gitea: actionlint las marca
   # como desconocidas. Ignorá esos avisos puntuales.

2. Correr los tests localmente como lo hará el runner:
   cd $WORK_DIR/app/backend-api && python3 -m venv .venv \\
     && .venv/bin/pip install -q -r requirements.txt && .venv/bin/python -m pytest -q

3. (Opcional, LIVE) Publicar en Gitea y ver el run real:
   RUN_GITEA_LIVE=1 bash $REPO/soluciones/10_app_integrador/01_lab_ci_gitea_actions.answers.sh

4. Validación local completa (sin red):
   bash $REPO/soluciones/10_app_integrador/01_lab_ci_gitea_actions.answers.sh

Cleanup:
   APP_CLEANUP_CONFIRM=$WORK_DIR \\
     bash $REPO/cleanup/10_app_integrador/01_lab_ci_gitea_actions.cleanup.sh
=================================================================
EOF
