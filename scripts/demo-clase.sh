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

# El módulo se busca por contenido, también dentro de unidades de un nivel
# como 02/unidad-01 (el prefijo 07_ no implica módulo 07).
MOD=""
for d in "$REPO"/[0-9][0-9] "$REPO"/[0-9][0-9]/*; do
  [[ -f "$d/scripts/$LAB.sh" ]] && MOD="${d#"$REPO"/}" && break
done
[[ -n "$MOD" ]] || { echo "ERROR: no encuentro $LAB.sh en ningún módulo o unidad" >&2; exit 1; }

GEN="$MOD/scripts/$LAB.sh"
ANS="$MOD/soluciones/$LAB.answers.sh"
CLN="$MOD/cleanup/$LAB.cleanup.sh"

# Detectar si es un lab de Vault (módulo 07) para pasar el token de cleanup
VAULT_CLEANUP_CONFIRM=""
case "$MOD" in
  07) VAULT_CLEANUP_CONFIRM="taskflow-vault" ;;
  07_hashicorp_vault) VAULT_CLEANUP_CONFIRM="taskflow-vault" ;;
  07/*) VAULT_CLEANUP_CONFIRM="taskflow-vault" ;;
esac
# Lab 02 y 03 del módulo 07 usan tokens específicos
[[ "$LAB" == *"sellado_desellado_rekey"* ]] && VAULT_CLEANUP_CONFIRM="taskflow-vault-seal"
[[ "$LAB" == *"external_secrets_vault"* ]] && VAULT_CLEANUP_CONFIRM="taskflow-vault-eso"

# Opción para saltar el generador (para labs donde el generador hace operaciones lentas en el cluster)
SKIP_GEN="${SKIP_GEN:-0}"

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
if [[ "$SKIP_GEN" == "1" ]]; then
  echo "  (omitido: SKIP_GEN=1)"
  sleep 1
else
  run bash "$GEN"
fi
pau

step "Resolver con la respuesta auto-verificable"
run bash "$ANS"
pau

step "Limpieza del escenario"
# Saltar limpieza en la corrida de calibración (DEMO_LOG=timing.tsv)
# para preservar el escenario y los archivos de estado para la grabación.
if [[ "${DEMO_LOG:-}" == *"timing.tsv" ]]; then
  show "bash $CLN (omitido en calibración)"
else
  show "VAULT_CLEANUP_CONFIRM=$VAULT_CLEANUP_CONFIRM bash $CLN"
  if [[ -n "$VAULT_CLEANUP_CONFIRM" ]]; then
    VAULT_CLEANUP_CONFIRM="$VAULT_CLEANUP_CONFIRM" bash "$CLN"
  else
    echo "si" | bash "$CLN"
  fi
fi
pau

log "fin"
