#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 04: workers con Gitea act_runner
# Módulo: 04_cicd
#
# Quita sólo /tmp/lab-cicd-runners y sus respuestas API locales si conserva la
# marca del lab. No lee gitea.env, no toca Docker, Gitea, workflows, runs ni
# runners; en particular nunca detiene o desregistra runner5-dind.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-cicd-runners"
EXPECTED_LAB="/tmp/lab-cicd-runners"
OWNER="04_lab_runners_github_hosted_y_self_hosted"

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2
  exit 1
}

if [[ ! -e "$LAB" ]]; then
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
  echo "No se tocó Gitea, runner5-dind, workflows ni runs."
  exit 0
fi
[[ -d "$LAB" ]] || {
  echo "ERROR: $LAB no es un directorio; se preserva" >&2
  exit 1
}
[[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] || {
  echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se preserva" >&2
  exit 1
}

echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
echo "  incluye state/ con respuestas API locales, nunca credenciales intencionalmente"
echo

rm -rf -- "$LAB"
echo "OK: limpieza local completada."
echo "NO se modificó Gitea, no se cancelaron/borraron runs y no se tocó runner5-dind."
