#!/usr/bin/env bash
# ============================================================================
# DEMO NARRADO genérico — 3 pasos: escenario, solución, limpieza.
# Lo ejecuta gen-clase.sh; la sincronización viene por SLEEPS.
# Uso: SLEEPS="1 2 3" DEMO_LOG=timing.tsv bash demo-clase.sh <lab>
# ============================================================================
set -u
LAB="${1:?uso: demo-clase.sh NN_lab_xxx}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO" || exit 1
export PATH="$HOME/devops-taskflow-tools/bin:$PATH"
export LC_ALL=C.UTF-8
export TERM=xterm-256color
export GIT_PAGER=cat PAGER=cat GIT_TERMINAL_PROMPT=0

# El módulo se busca por contenido: los labs se numeran dentro de su módulo
# (el prefijo 07_ no implica módulo 07).
MOD=""
for d in "$REPO"/[0-9][0-9]; do
  [[ -f "$d/scripts/$LAB.sh" ]] && MOD="$(basename "$d")" && break
done
[[ -n "$MOD" ]] || { echo "ERROR: no encuentro $LAB.sh en ningún módulo" >&2; exit 1; }

GEN="$MOD/scripts/$LAB.sh"
ANS="$MOD/soluciones/$LAB.answers.sh"
CLN="$MOD/cleanup/$LAB.cleanup.sh"

read -ra SL <<< "${SLEEPS:-0 0 0}"
LOG="${DEMO_LOG:-/dev/null}"
i=0

log()  { printf '%s\t%s\n' "$(date +%s.%N)" "$*" >> "$LOG"; }
step() {
  i=$((i + 1))
  printf '\n\033[1;36m== Paso %d — %s\033[0m\n' "$i" "$1"
  log "step$i"
}
show() { printf '\033[1;33m$ %s\033[0m\n' "$*"; }
run()  { show "$*"; "$@"; }
pau()  { sleep "${SL[$((i - 1))]:-0}"; }

step "Generar el escenario"
run bash "$GEN"
pau

step "Resolver con la respuesta auto-verificable"
run bash "$ANS"
pau

step "Limpieza del escenario"
show "bash $CLN"
# "si" por stdin: los cleanups nuevos del curso piden confirmación antes de
# destruir (lab 08). Los que no la piden ignoran el stdin sin efecto.
echo "si" | bash "$CLN"
pau

log "fin"
