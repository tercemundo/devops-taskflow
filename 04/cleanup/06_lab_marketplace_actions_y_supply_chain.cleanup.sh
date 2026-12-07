#!/usr/bin/env bash
# ============================================================================
# CLEANUP — CI/CD 06: Marketplace Actions y supply chain en Gitea
# Limpieza exclusivamente LOCAL e idempotente. No consulta Gitea/GitHub, no
# borra repos, acciones, runners, imágenes, cachés ni cualquier otro directorio.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-cicd-marketplace"
EXPECTED_LAB="/tmp/lab-cicd-marketplace"
MARKER_NAME=".taskflow-lab-owner"
MARKER_VALUE="taskflow-lab06-supply-chain-v1"

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada; no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2
  exit 1
}

if [[ ! -e "$LAB" ]]; then
  echo "$LAB no existe: limpieza local ya realizada."
  echo "OK: Gitea/GitHub no fueron consultados ni modificados."
  exit 0
fi
[[ -d "$LAB" && -O "$LAB" ]] || {
  echo "ERROR: ruta local insegura o ajena; se preserva $LAB" >&2
  exit 1
}
[[ -f "$LAB/$MARKER_NAME" ]] || {
  echo "ERROR: falta la marca de propiedad; se preserva $LAB" >&2
  exit 1
}
grep -Fxq "$MARKER_VALUE" "$LAB/$MARKER_NAME" || {
  echo "ERROR: marca de propiedad inesperada; se preserva $LAB" >&2
  exit 1
}

echo "OBJETO LOCAL EXACTO A ELIMINAR:"
echo "  directorio: $LAB"
echo "  tamaño: $(du -sh "$LAB" 2>/dev/null | cut -f1)"
echo "  incluye: workflow, acción local, ejemplos y reportes de state/"
echo "  NO incluye: repositorios, acciones remotas, runners, redes ni imágenes"
rm -rf -- "$LAB"
echo "OK: limpieza local completada; no se ejecutó ninguna operación remota."
