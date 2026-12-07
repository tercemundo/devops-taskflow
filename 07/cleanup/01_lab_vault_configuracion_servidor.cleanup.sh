#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01 (07_hashicorp_vault): configuración del servidor
# Módulo: 07_hashicorp_vault
#
#   1. Detiene el proceso `vault server` de este lab (por PID verificado)
#   2. Sólo con VAULT_CLEANUP_CONFIRM=taskflow-vault borra /tmp/lab-infra-vault:
#      data/ (secretos cifrados con las unseal keys), init.json (llaves y root
#      token), logs y el binario
#
# Sin el token únicamente DETIENE el proceso y avisa. El binario de Vault queda
# cacheado en ${TMPDIR:-/tmp}/vault-cache (verificado por SHA256) para no
# re-descargar 178 MB en cada corrida.
#
# NO toca el cluster, Docker ni el módulo de laboratorios de otros módulos.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-vault"
EXPECTED_LAB="/tmp/lab-infra-vault"
OWNER="01_lab_vault_configuracion_servidor"
CONFIRM_TOKEN="taskflow-vault"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

# --- 1. Detener el server ---------------------------------------------------
if [[ -f "$LAB/server.pid" ]]; then
  pid="$(cat "$LAB/server.pid" 2>/dev/null || true)"
  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
    # Verificación de identidad: el PID debe ser un `vault server` con NUESTRA config.
    cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
    if [[ "$cmdline" == *"vault server"* && "$cmdline" == *"$LAB/config.hcl"* ]]; then
      echo "OBJETO A DETENER (proceso de este ejercicio)"
      echo "  pid:  $pid"
      echo "  cmd:  $cmdline"
      echo
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
      if kill -0 "$pid" 2>/dev/null; then
        echo "AVISO: el proceso no terminó con SIGTERM; no se usa SIGKILL automáticamente."
        echo "       Revisá: ps -fp $pid"
      else
        echo "OK: server de Vault detenido."
      fi
    else
      echo "AVISO: el pid $pid no parece el server de este lab; no se mata."
      echo "       cmdline: ${cmdline:-<no legible>}"
    fi
  else
    echo "OK: el server de este lab no está corriendo."
  fi
else
  echo "OK: no hay server.pid; nada que detener."
fi

# --- 2. Borrar el escenario -------------------------------------------------
if [[ -e "$LAB" ]]; then
  if [[ "${VAULT_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
    echo
    echo "OBJETO QUE SE ELIMINARÍA (exclusivo de este ejercicio)"
    echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
    echo "  incluye:    data/ con secretos cifrados, init.json con las 5 unseal"
    echo "              keys y el root token, logs y el binario"
    echo
    echo "AVISO: sin el token sólo se detuvo el proceso; el directorio NO se borra."
    echo "       Volvé a correr con: VAULT_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
    exit 0
  fi

  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"

  echo
  echo "OBJETO A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye:    init.json (llaves + root token), data/ y logs/"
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
