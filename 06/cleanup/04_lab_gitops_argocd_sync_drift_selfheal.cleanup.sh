#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 04 (06_helm_gitops): GitOps con ArgoCD
# Módulo: 06_helm_gitops
#
# ORDEN (importante: ArgoCD primero, para que no recree lo que se borra):
#   1. Borrar la Application con cascade (elimina los recursos que gestiona)
#   2. Desinstalar ArgoCD (Helm) y borrar el namespace taskflow-argocd
#   3. Borrar el namespace taskflow-gitops-app si quedó
#   4. Borrar el repo taskflow-gitops-lab de Gitea (sólo ese repo)
#   5. Borrar los CRDs de ArgoCD si no quedan releases usándolos
#   6. Borrar /tmp/lab-infra-gitops si tiene la marca del lab
#
# Requiere GITOPS_CLEANUP_CONFIRM=taskflow-gitops para los borrados de cluster
# y del repo remoto.
# NO toca monitoring, kube-system, k3d, el contenedor de Gitea (ni su red), ni
# otros repos de Gitea.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-gitops"
EXPECTED_LAB="/tmp/lab-infra-gitops"
OWNER="04_lab_gitops_argocd_sync_drift_selfheal"
ARGOCD_NS="taskflow-argocd"
APP_NS="taskflow-gitops-app"
APP_NAME="taskflow-gitops-demo"
REPO_NAME="taskflow-gitops-lab"
GITEA_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
CONFIRM_TOKEN="taskflow-gitops"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
command -v helm >/dev/null 2>&1 || die "falta helm"

# Sólo se procede con token: los borrados son en el cluster y en Gitea.
if [[ "${GITOPS_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - Application $APP_NAME (namespace $ARGOCD_NS) y SUS recursos en $APP_NS"
  echo "  - release Helm argocd y namespace $ARGOCD_NS"
  echo "  - namespace $APP_NS (si quedara)"
  echo "  - repo de Gitea: taskflow/$REPO_NAME"
  echo "  - CRDs de ArgoCD (si ningún otro release los usa)"
  echo "  - directorio $LAB"
  echo
  echo "AVISO: no se borra nada sin confirmación."
  echo "       Volvé a correr con: GITOPS_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "Confirmado con GITOPS_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
echo

# --- 1. Application con cascade --------------------------------------------
if kubectl get application -n "$ARGOCD_NS" "$APP_NAME" >/dev/null 2>&1; then
  echo "OBJETO A ELIMINAR (Application de este ejercicio)"
  echo "  application: $APP_NAME"
  echo "  namespace:   $ARGOCD_NS"
  echo "  efecto:      cascade (borra los recursos que gestiona en $APP_NS)"
  echo
  # Sin --cascade=foreground, el finalizer puede quedarse colgado.
  kubectl patch application -n "$ARGOCD_NS" "$APP_NAME" --type merge \
    -p '{"metadata":{"finalizers":[]}}' >/dev/null 2>&1 || true
  kubectl delete application -n "$ARGOCD_NS" "$APP_NAME" \
    --ignore-not-found --wait=true --timeout=180s >/dev/null 2>&1 || true
  kubectl get application -n "$ARGOCD_NS" "$APP_NAME" >/dev/null 2>&1 \
    && echo "AVISO: la Application sigue presente (seguirá el borrado del namespace)"
  echo "OK: Application gestionada."
else
  echo "OK: la Application $APP_NAME no existe."
fi

# --- 2. ArgoCD --------------------------------------------------------------
if helm status argocd -n "$ARGOCD_NS" >/dev/null 2>&1; then
  echo "OBJETO A ELIMINAR (release de ArgoCD de este ejercicio)"
  echo "  release:   argocd"
  echo "  namespace: $ARGOCD_NS"
  echo
  helm uninstall argocd -n "$ARGOCD_NS" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do
    helm status argocd -n "$ARGOCD_NS" >/dev/null 2>&1 || break
    sleep 2
  done
  echo "OK: ArgoCD desinstalado."
else
  echo "OK: el release argocd no existe."
fi

# --- 3. Namespaces ----------------------------------------------------------
for ns in "$ARGOCD_NS" "$APP_NS"; do
  if kubectl get ns "$ns" >/dev/null 2>&1; then
    echo "OBJETO A ELIMINAR (namespace de este ejercicio): $ns"
    kubectl delete ns "$ns" --wait=false >/dev/null 2>&1 || true
    for _ in $(seq 1 60); do
      kubectl get ns "$ns" >/dev/null 2>&1 || break
      sleep 3
    done
    kubectl get ns "$ns" >/dev/null 2>&1 \
      && echo "AVISO: $ns sigue Terminating (el cluster lo completará solo)" \
      || echo "OK: namespace $ns eliminado."
  else
    echo "OK: el namespace $ns no existe."
  fi
done

# --- 4. Repo de Gitea (sólo el del lab) ------------------------------------
if [[ -f "$GITEA_ENV" ]]; then
  GITEA_TOKEN="$(grep '^GITEA_TOKEN=' "$GITEA_ENV" | cut -d= -f2- || true)"
  GITEA_USER="$(grep '^GITEA_ADMIN_USER=' "$GITEA_ENV" | cut -d= -f2- || echo taskflow)"
  GITEA_USER="${GITEA_USER:-taskflow}"
  if [[ -n "$GITEA_TOKEN" ]]; then
    repo_url="http://localhost:3000/api/v1/repos/$GITEA_USER/$REPO_NAME"
    if curl -sf -H "Authorization: token $GITEA_TOKEN" "$repo_url" >/dev/null 2>&1; then
      echo "OBJETO A ELIMINAR (repo remoto de este ejercicio): $GITEA_USER/$REPO_NAME"
      code="$(curl -s -o /dev/null -w '%{http_code}' -X DELETE \
        -H "Authorization: token $GITEA_TOKEN" "$repo_url")"
      case "$code" in
        204|200) echo "OK: repo $GITEA_USER/$REPO_NAME eliminado." ;;
        *)       echo "AVISO: no se pudo borrar el repo (HTTP $code)." ;;
      esac
    else
      echo "OK: el repo $GITEA_USER/$REPO_NAME no existe."
    fi
  else
    echo "AVISO: no hay GITEA_TOKEN; el repo remoto no se toca."
  fi
else
  echo "AVISO: falta $GITEA_ENV; el repo remoto no se toca."
fi

# --- 5. CRDs de ArgoCD (sólo si nadie más los usa) -------------------------
for crd in applications.argoproj.io appprojects.argoproj.io applicationsets.argoproj.io; do
  if kubectl get crd "$crd" >/dev/null 2>&1; then
    if kubectl get crd "$crd" -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-namespace}' 2>/dev/null \
         | grep -qx "$ARGOCD_NS"; then
      echo "OBJETO A ELIMINAR (CRD huérfano de este ejercicio): $crd"
      kubectl delete crd "$crd" --wait=true --timeout=120s >/dev/null 2>&1 \
        && echo "OK: CRD $crd eliminado." \
        || echo "AVISO: no se pudo borrar el CRD $crd."
    else
      echo "OK: el CRD $crd pertenece a otro release; se preserva."
    fi
  fi
done

# --- 6. Directorio local ---------------------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  echo "OBJETO LOCAL A ELIMINAR: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe."
fi

echo
echo "OK: limpieza completada."
echo "NO se tocó monitoring, kube-system, el contenedor de Gitea, su red ni otros repos."
echo "NO se borró el cluster k3d ni el stack de Gitea."
