#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02 (07_hashicorp_vault): sellado, desellado, rekey y
#           auto-unseal
# Módulo: 07_hashicorp_vault
#
#   1. Detiene los DOS servers de este lab (core en 8200 y edge en 8210).
#      Cada PID se valida contra /proc/<pid>/cmdline antes de matar: sólo se
#      toca un `vault server` con la config de ESTE lab.
#   2. Sólo con VAULT_CLEANUP_CONFIRM=taskflow-vault-seal borra
#      /tmp/lab-infra-vault-seal: data/ de ambos Vault, core-init.json (las
#      unseal keys vigentes + root token), logs y binario.
#
# Sin el token únicamente DETIENE los procesos y avisa. NO toca el cluster,
# Docker ni los escenarios de otros labs.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-vault-seal"
EXPECTED_LAB="/tmp/lab-infra-vault-seal"
OWNER="02_lab_vault_sellado_desellado_rekey"
CONFIRM_TOKEN="taskflow-vault-seal"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

# --- 1. Detener los servers de este lab -------------------------------------
stop_server() {  # stop_server <nombre> <config>
  local name="$1" cfg="$2" pidfile="$LAB/$1.pid" pid cmd
  [[ -f "$pidfile" ]] || { echo "OK: $name sin server.pid (nada que detener)."; return 0; }
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  if [[ -z "$pid" ]] || ! kill -0 "$pid" 2>/dev/null; then
    echo "OK: el $name de este lab no está corriendo."
    return 0
  fi
  cmd="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
  if [[ "$cmd" == *"vault server"* && "$cmd" == *"$cfg"* ]]; then
    echo "OBJETO A DETENER (proceso de este ejercicio)"
    echo "  $name: pid $pid"
    echo "  cmd:   $cmd"
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
    if kill -0 "$pid" 2>/dev/null; then
      echo "AVISO: el $name no terminó con SIGTERM; no se usa SIGKILL automáticamente."
      echo "       Revisá: ps -fp $pid"
    else
      echo "OK: $name detenido."
    fi
  else
    echo "AVISO: el pid de $name.pid no parece un server de este lab; no se mata."
    echo "       cmdline: ${cmd:-<no legible>}"
  fi
}

stop_server core "$LAB/core.hcl"
stop_server edge "$LAB/edge.hcl"

# --- 2. Borrar el escenario -------------------------------------------------
if [[ -e "$LAB" ]]; then
  if [[ "${VAULT_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
    echo
    echo "OBJETO QUE SE ELIMINARÍA (exclusivo de este ejercicio)"
    echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
    echo "  incluye:    data/ de ambos Vault, state/core-init.json con las"
    echo "              unseal keys y el root token, logs y el binario"
    echo
    echo "AVISO: sin el token sólo se detuvieron los procesos; el directorio NO se borra."
    echo "       Volvé a correr con: VAULT_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
    exit 0
  fi

  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"

  echo
  echo "OBJETO A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye:    init del core (llaves + root token), data/ y logs/"
  echo
  rm -rf -- "$LAB"
  echo "OK: escenario eliminado (llaves y secretos incluidos)."
else
  echo "OK: $LAB no existe; nada que borrar."
fi

echo
echo "OK: limpieza completada."
echo "NO se tocó el cluster, Docker, ni otros laboratorios."
echo "Caché del binario (reutilizable): ${TMPDIR:-/tmp}/vault-cache"
