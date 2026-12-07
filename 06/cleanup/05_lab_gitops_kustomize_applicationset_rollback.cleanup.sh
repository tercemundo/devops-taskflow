#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 05 (06_helm_gitops): Kustomize + ApplicationSet + rollback
# Módulo: 06_helm_gitops
#
# ORDEN:
#   1. ApplicationSet (sin cascade: se borran las Applications explícitamente)
#   2. Applications ks-dev / ks-prod con cascade (borran SUS recursos)
#   3. Namespaces taskflow-gitops-dev y taskflow-gitops-prod
#   4. Secret de credenciales del repo
#   5. Repo taskflow-gitops-kustomize de Gitea (sólo ese)
#   6. Directorio /tmp/lab-infra-kustomize
#
# ArgoCD NO se desinstala: puede ser el del lab 04 o el compartido. Si este lab
# lo instaló, se indica al final cómo quitarlo.
#
# Requiere GITOPS_CLEANUP_CONFIRM=taskflow-kustomize.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-kustomize"
EXPECTED_LAB="/tmp/lab-infra-kustomize"
OWNER="05_lab_gitops_kustomize_applicationset_rollback"
ARGOCD_NS="taskflow-argocd"
DEV_NS="taskflow-gitops-dev"
PROD_NS="taskflow-gitops-prod"
APPSET_NAME="kustomize-envs"
REPO_NAME="taskflow-gitops-kustomize"
REPO_CREDS="kustomize-repo-creds"
GITEA_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
CONFIRM_TOKEN="taskflow-kustomize"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"

if [[ "${GITOPS_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - ApplicationSet $APPSET_NAME y las Applications ks-dev/ks-prod"
  echo "  - recursos que gestionan en $DEV_NS y $PROD_NS"
  echo "  - namespaces $DEV_NS y $PROD_NS"
  echo "  - Secret $REPO_CREDS (namespace $ARGOCD_NS)"
  echo "  - repo de Gitea: taskflow/$REPO_NAME"
  echo "  - directorio $LAB"
  echo
  echo "NO se desinstala ArgoCD (puede ser el del lab 04)."
  echo "AVISO: no se borra nada sin confirmación."
  echo "       Volvé a correr con: GITOPS_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "Confirmado con GITOPS_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
echo

# --- 1. ApplicationSet -------------------------------------------------------
if kubectl get applicationset -n "$ARGOCD_NS" "$APPSET_NAME" >/dev/null 2>&1; then
  echo "OBJETO A ELIMINAR (ApplicationSet de este ejercicio)"
  echo "  applicationset: $APPSET_NAME"
  echo "  namespace:      $ARGOCD_NS"
  echo "  efecto:         deja de generar/regenerar Applications"
  echo
  kubectl patch applicationset -n "$ARGOCD_NS" "$APPSET_NAME" --type merge \
    -p '{"metadata":{"finalizers":[]}}' >/dev/null 2>&1 || true
  kubectl delete applicationset -n "$ARGOCD_NS" "$APPSET_NAME" \
    --ignore-not-found --wait=true --timeout=120s >/dev/null 2>&1 || true
  echo "OK: ApplicationSet $APPSET_NAME eliminado."
else
  echo "OK: el ApplicationSet $APPSET_NAME no existe."
fi

# --- 2. Applications con cascade --------------------------------------------
for app in ks-dev ks-prod; do
  if kubectl get application -n "$ARGOCD_NS" "$app" >/dev/null 2>&1; then
    echo "OBJETO A ELIMINAR (Application de este ejercicio): $app"
    kubectl patch application -n "$ARGOCD_NS" "$app" --type merge \
      -p '{"metadata":{"finalizers":[]}}' >/dev/null 2>&1 || true
    kubectl delete application -n "$ARGOCD_NS" "$app" \
      --ignore-not-found --wait=true --timeout=180s >/dev/null 2>&1 || true
    echo "OK: Application $app eliminada (y sus recursos)."
  else
    echo "OK: la Application $app no existe."
  fi
done

# --- 3. Namespaces ----------------------------------------------------------
for ns in "$DEV_NS" "$PROD_NS"; do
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

# --- 4. Secret de credenciales ----------------------------------------------
if kubectl get secret -n "$ARGOCD_NS" "$REPO_CREDS" >/dev/null 2>&1; then
  echo "OBJETO A ELIMINAR (Secret con el token de este ejercicio): $REPO_CREDS"
  kubectl delete secret -n "$ARGOCD_NS" "$REPO_CREDS" --ignore-not-found >/dev/null 2>&1 || true
  echo "OK: Secret $REPO_CREDS eliminado."
else
  echo "OK: el Secret $REPO_CREDS no existe."
fi

# --- 5. Repo de Gitea -------------------------------------------------------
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

# --- 6. Directorio local ----------------------------------------------------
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
echo "ArgoCD NO se desinstaló (lo comparte el lab 04). Si este lab lo instaló y"
echo "querés quitarlo: helm uninstall argocd -n $ARGOCD_NS"
