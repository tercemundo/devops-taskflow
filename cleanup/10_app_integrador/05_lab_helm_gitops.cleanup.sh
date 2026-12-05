#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 05 (10_app_integrador): Helm + GitOps
# Módulo: 10_app_integrador
#
# Borra por defecto (lo que este lab creó):
#   . la Application de ArgoCD `taskflow` (con finalizer → borra lo que gestiona)
#   . el namespace taskflow-gitops (stack entregado por ArgoCD)
#   . el Secret de repo `repo-taskflow-gitops` en taskflow-argocd
#   . el escenario /tmp/lab-app-helm-gitops
#
# NO desinstala el release Helm de taskflow-app salvo que se pase
# APP_CLEANUP_HELM=1: ese release "helmificó" el stack del lab 03 y puede
# querer conservarse para seguir probando.
#
# Requiere APP_CLEANUP_CONFIRM=/tmp/lab-app-helm-gitops. Sin el token sólo lista.
# NO toca monitoring, Gitea, argocd (el operador), ESO ni otros namespaces.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-app-helm-gitops"
EXPECTED_LAB="/tmp/lab-app-helm-gitops"
OWNER="05_lab_helm_gitops"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
APP_NAME="taskflow"
ARGOCD_NS="taskflow-argocd"
GITOPS_NS="${GITOPS_NS:-taskflow-gitops}"
HELM_NS="${HELM_NS:-taskflow-app}"
CONFIRM_TOKEN="$EXPECTED_LAB"
REMOVE_HELM="${APP_CLEANUP_HELM:-0}"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpia un enlace simbólico: $LAB"

command -v kubectl >/dev/null 2>&1 || {
  [[ -x "$TOOLS_DIR/bin/kubectl" ]] && export PATH="$TOOLS_DIR/bin:$PATH" || die "falta kubectl"; }
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
if [[ -x "$TOOLS_DIR/bin/helm" ]]; then export PATH="$TOOLS_DIR/bin:$PATH"; fi

if [[ "${APP_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - Application ArgoCD $ARGOCD_NS/taskflow (finalizer → borra sus recursos)"
  echo "  - namespace $GITOPS_NS (stack entregado por GitOps)"
  echo "  - Secret $ARGOCD_NS/repo-taskflow-gitops"
  echo "  - directorio $LAB"
  if [[ "$REMOVE_HELM" == "1" ]]; then
    echo "  - release Helm $APP_NAME en $HELM_NS (APP_CLEANUP_HELM=1)"
  else
    echo "  (el release Helm $APP_NAME en $HELM_NS SE CONSERVA;"
    echo "   usá APP_CLEANUP_HELM=1 si también lo querés desinstalar)"
  fi
  echo
  echo "NO se toca: monitoring, Gitea, el operador argocd, ESO ni otros namespaces."
  echo
  echo "AVISO: sin el token no se borra nada. Volvé a correr con:"
  echo "       APP_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "==> Limpieza confirmada ($CONFIRM_TOKEN)"

# 1) Application de ArgoCD. Su finalizer borra los recursos gestionados.
if kubectl -n "$ARGOCD_NS" get application "$APP_NAME" >/dev/null 2>&1; then
  kubectl -n "$ARGOCD_NS" delete application "$APP_NAME" --wait=false >/dev/null 2>&1 \
    && echo "  Application $APP_NAME: borrado iniciado" \
    || echo "  AVISO: no se pudo borrar la Application $APP_NAME"
  for _ in $(seq 1 40); do
    kubectl -n "$ARGOCD_NS" get application "$APP_NAME" >/dev/null 2>&1 || break
    sleep 3
  done
  if kubectl -n "$ARGOCD_NS" get application "$APP_NAME" >/dev/null 2>&1; then
    echo "  AVISO: la Application sigue presente (¿finalizer retenido?)"
    echo "         revisá: kubectl -n $ARGOCD_NS get application $APP_NAME -o yaml"
  else
    echo "  Application $APP_NAME eliminada"
  fi
else
  echo "  Application $APP_NAME no existía"
fi

# 2) Secret del repo en ArgoCD.
if kubectl -n "$ARGOCD_NS" get secret repo-taskflow-gitops >/dev/null 2>&1; then
  kubectl -n "$ARGOCD_NS" delete secret repo-taskflow-gitops >/dev/null 2>&1 \
    && echo "  Secret repo-taskflow-gitops eliminado" \
    || echo "  AVISO: no se pudo borrar el Secret repo-taskflow-gitops"
else
  echo "  Secret repo-taskflow-gitops no existía"
fi

# 3) Namespace del stack GitOps (sólo si es el que creó este lab).
if kubectl get ns "$GITOPS_NS" >/dev/null 2>&1; then
  kubectl delete ns "$GITOPS_NS" --wait=false >/dev/null 2>&1 || true
  echo "  namespace $GITOPS_NS: borrado iniciado"
  for _ in $(seq 1 40); do
    kubectl get ns "$GITOPS_NS" >/dev/null 2>&1 || { echo "  $GITOPS_NS eliminado"; break; }
    sleep 3
  done
  kubectl get ns "$GITOPS_NS" >/dev/null 2>&1 && \
    echo "  AVISO: $GITOPS_NS sigue Terminating"
else
  echo "  namespace $GITOPS_NS no existía"
fi

# 4) Release Helm (opcional).
if [[ "$REMOVE_HELM" == "1" ]]; then
  if helm status "$APP_NAME" -n "$HELM_NS" >/dev/null 2>&1; then
    helm uninstall "$APP_NAME" -n "$HELM_NS" >/dev/null 2>&1 \
      && echo "  release Helm $APP_NAME desinstalado de $HELM_NS" \
      || echo "  AVISO: no se pudo desinstalar el release $APP_NAME"
    echo "  NOTA: el namespace $HELM_NS y el PVC de MariaDB NO se borran acá."
  else
    echo "  release Helm $APP_NAME no existía en $HELM_NS"
  fi
fi

# 5) Escenario local.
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
echo "OK: limpieza del lab 05 completada."
echo "NO se tocaron: monitoring, Gitea, el operador argocd, ESO ni otros namespaces."
