#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 04 (08_app_integrador): Ingress + microservicios
# Módulo: 08_app_integrador
#
# Borra SÓLO la capa de exposición de este lab: los Ingress y el Middleware.
# NO borra los Deployments/Services/namespace (eso es el lab 03).
#
# Requiere APP_CLEANUP_CONFIRM=/tmp/lab-app-ingress. Sin el token sólo lista.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-app-ingress"
EXPECTED_LAB="/tmp/lab-app-ingress"
OWNER="04_lab_ingress_microservicios"
NS="${NS:-taskflow-app}"
CONFIRM_TOKEN="$EXPECTED_LAB"
TOOLS_DIR="/home/devops/devops-taskflow-tools"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpia un enlace simbólico: $LAB"

command -v kubectl >/dev/null 2>&1 || {
  [[ -x "$TOOLS_DIR/bin/kubectl" ]] && export PATH="$TOOLS_DIR/bin:$PATH" || die "falta kubectl"; }
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"

if [[ "${APP_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - Ingress $NS/taskflow        (frontend)"
  echo "  - Ingress $NS/taskflow-audit  (audit-worker /audit)"
  echo "  - Middleware $NS/strip-audit"
  echo "  - directorio $LAB"
  echo
  echo "NO se toca: el stack base (Deployments, Services, namespace) del lab 03."
  echo
  echo "AVISO: sin el token no se borra nada. Volvé a correr con:"
  echo "       APP_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "==> Limpieza confirmada ($CONFIRM_TOKEN)"

for ing in taskflow-audit taskflow; do
  if kubectl -n "$NS" get ingress "$ing" >/dev/null 2>&1; then
    owner="$(kubectl -n "$NS" get ingress "$ing" -o jsonpath='{.metadata.labels.taskflow\.io/lab-owner}' 2>/dev/null || true)"
    if [[ "$owner" == "08_app_integrador" ]]; then
      kubectl -n "$NS" delete ingress "$ing" >/dev/null 2>&1 && echo "  Ingress $ing eliminado" \
        || echo "  AVISO: no se pudo borrar $ing"
    else
      echo "  AVISO: $ing no tiene la marca del lab (owner='${owner:-ninguna}'); NO se borra"
    fi
  else
    echo "  Ingress $ing no existía"
  fi
done

if kubectl -n "$NS" get middleware strip-audit >/dev/null 2>&1; then
  kubectl -n "$NS" delete middleware strip-audit >/dev/null 2>&1 \
    && echo "  Middleware strip-audit eliminado" || echo "  AVISO: no se pudo borrar strip-audit"
else
  echo "  Middleware strip-audit no existía"
fi

if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  rm -rf -- "$LAB"
  echo "  $LAB eliminado"
else
  echo "  $LAB no existía"
fi

echo
echo "OK: limpieza del lab 04 completada (el stack base del lab 03 sigue en pie)."
