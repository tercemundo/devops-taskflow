#!/usr/bin/env bash
# ============================================================================
# LAB 04 — Workers de Gitea act_runner: contenedor, host, labels y capacidad
# Genera archivos exclusivamente en /tmp/lab-cicd-runners (nombre histórico).
# No descarga/registra runners, no consulta Gitea ni despacha workflows.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-runners"
EXPECTED_WORK_DIR="/tmp/lab-cicd-runners"
OWNER="04_lab_runners_github_hosted_y_self_hosted"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

umask 077
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/.gitea/workflows" "$WORK_DIR/state"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > .gitea/workflows/runners-comparativo.yml
name: taskflow-lab-runners

# Manual: evita ejecutar el job host en cada push.
on:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: taskflow-runners-${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: false

jobs:
  contenedor:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    container:
      # En DinD, host es el namespace del contenedor runner, no el host físico.
      options: --network host
    steps:
      - name: Checkout integrado, sin acciones externas
        uses: builtin:checkout

      - name: Diagnóstico no secreto en contenedor
        shell: bash
        env:
          TF_RUNNER_NAME: ${{ runner.name }}
          TF_RUNNER_OS: ${{ runner.os }}
          TF_RUNNER_ARCH: ${{ runner.arch }}
        run: |
          set -euo pipefail
          printf 'selector=%s\n' 'ubuntu-latest'
          printf 'backend=%s\n' 'docker'
          printf 'runner.name=%s\n' "$TF_RUNNER_NAME"
          printf 'runner.os=%s\n' "$TF_RUNNER_OS"
          printf 'runner.arch=%s\n' "$TF_RUNNER_ARCH"
          printf '%s\n' 'Sin secretos, entorno completo, hostname, workspace ni rutas.'

  host:
    # Array de labels: todos son obligatorios; no es una lista de fallback.
    # lab-host:host ejecuta en el entorno del runner, no en un contenedor de job.
    runs-on: [lab-host]
    timeout-minutes: 5
    steps:
      - name: Diagnóstico no secreto en el entorno del runner
        shell: bash
        env:
          TF_RUNNER_NAME: ${{ runner.name }}
          TF_RUNNER_OS: ${{ runner.os }}
          TF_RUNNER_ARCH: ${{ runner.arch }}
        run: |
          set -euo pipefail
          printf 'selector=%s\n' 'lab-host'
          printf 'backend=%s\n' 'host'
          printf 'runner.name=%s\n' "$TF_RUNNER_NAME"
          printf 'runner.os=%s\n' "$TF_RUNNER_OS"
          printf 'runner.arch=%s\n' "$TF_RUNNER_ARCH"
          printf '%s\n' 'Sin secretos, entorno completo, hostname, workspace ni rutas.'
EOF

cat <<'EOF' > runner-config.example.yml
# FRAGMENTO DE REFERENCIA del runner5-dind EXISTENTE: no se aplica ni registra.
# Los labels combinan nombre seleccionable y backend después del primer ':'.
runner:
  capacity: 1
  labels:
    - "ubuntu-latest:docker://docker.gitea.com/runner-images:ubuntu-latest"
    - "lab-host:host"

container:
  # Los jobs de contenedor alcanzan Gitea como gitea:3000 y registry:5000.
  # Los jobs comparten el namespace de red del runner DinD, no el del host físico.
  network: host
  # Los jobs normales no necesitan modo privileged; DinD pertenece al servicio
  # aislado del runner y su daemon no es el daemon del host.
  privileged: false
  # Sin bind mounts arbitrarios. En particular, jamás exponer el socket Docker
  # del host: quien lo controla puede crear contenedores privilegiados.
  valid_volumes: []
EOF

cat <<'EOF' > .gitignore
state/
EOF

cat <<EOF
=================================================================
ESCENARIO DE WORKERS GITEA LISTO EN: $WORK_DIR
CONSIGNA (act_runner existente, sin descargar ni registrar runners):
1. Compará .gitea/workflows/runners-comparativo.yml:
   runs-on: ubuntu-latest (contenedor) y runs-on: [lab-host] (entorno runner).
2. Revisá runner-config.example.yml: array de labels, capacity: 1, red compartida
   y valid_volumes vacío. El fragmento NO modifica la configuración real.
3. Gitea se ve como http://localhost:3000 desde el host y http://gitea:3000
   desde el namespace de red del runner DinD.
4. Validación local sin API ni runs:
   bash soluciones/06_cicd/04_lab_runners_github_hosted_y_self_hosted.answers.sh
5. Consulta live del runner5-dind registrado/online, con credenciales ocultas:
   RUN_GITEA_LIVE=1 bash soluciones/06_cicd/04_lab_runners_github_hosted_y_self_hosted.answers.sh
6. Además RUN_GITEA_DIAGNOSTIC=1 habilita UN dispatch manual no secreto, sólo
   si este workflow ya existe en el repo indicado. No se publica código aquí.
7. Jobs host o privileged ejecutan código con mucha más confianza: nunca los uses
   con forks/código no confiable. No se monta /var/run/docker.sock del host.
NO se consultó Gitea, no hubo dispatch, descarga, registro ni git mutations.
=================================================================
EOF
