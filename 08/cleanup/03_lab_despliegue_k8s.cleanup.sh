#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 03 (08_app_integrador): despliegue base en Kubernetes
# Módulo: 08_app_integrador
#
# Borra el namespace de la app (StatefulSet, Deployments, Services, ConfigMap,
# Secret y el PVC de MariaDB) y el escenario local.
#
# Requiere APP_CLEANUP_CONFIRM=taskflow-app. Sin el token sólo lista.
# ORDEN: borra el namespace (que arrastra todo) y espera a que termine; no
# desinstala nada de otros labs. NO toca monitoring, Gitea, argocd ni ESO.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-app-k8s"
EXPECTED_LAB="/tmp/lab-app-k8s"
OWNER="03_lab_despliegue_k8s"
NS="${NS:-taskflow-app}"
CONFIRM_TOKEN="taskflow-app"
TOOLS_DIR="/home/devops/devops-taskflow-tools"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpia un enlace simbólico: $LAB"

command -v kubectl >/dev/null 2>&1 || {
  [[ -x "$TOOLS_DIR/bin/kubectl" ]] && export PATH="$TOOLS_DIR/bin:$PATH" || die "falta kubectl"; }
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"

listado() {
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - namespace $NS COMPLETO:"
  echo "      StatefulSet mariadb + PVC data-mariadb-0"
  echo "      Deployments backend-api, audit-worker, frontend"
  echo "      Services mariadb, backend-api, audit-worker, frontend"
  echo "      ConfigMap app-config, Secret db-credentials"
  echo "      (e Ingress si el lab 04 lo creó en este mismo namespace)"
  echo "  - directorio $LAB"
}

if [[ "${APP_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  listado
  echo
  echo "AVISO: sin el token no se borra nada. Volvé a correr con:"
  echo "       APP_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "==> Limpieza confirmada ($CONFIRM_TOKEN)"

if kubectl get ns "$NS" >/dev/null 2>&1; then
  label="$(kubectl get ns "$NS" -o jsonpath='{.metadata.labels.taskflow\.io/lab-owner}' 2>/dev/null || true)"
  if [[ "$label" == "08_app_integrador" ]]; then
    echo "==> Borrando el namespace $NS (arrastra todos sus objetos)"
    kubectl delete ns "$NS" --wait=false >/dev/null 2>&1 || true
    echo "  eliminación iniciada; esperando a que termine (máx 180s)..."
    for _ in $(seq 1 60); do
      kubectl get ns "$NS" >/dev/null 2>&1 || { echo "  $NS eliminado"; break; }
      sleep 3
    done
    if kubectl get ns "$NS" >/dev/null 2>&1; then
      echo "  AVISO: $NS sigue Terminating (¿algún finalizer lo retiene?)"
      echo "         revisá: kubectl get ns $NS -o json | grep finalizers"
    fi
  else
    echo "  AVISO: $NS no tiene la marca del lab (owner='${label:-ninguna}'); NO se borra."
    echo "         Si estás seguro, borralo a mano: kubectl delete ns $NS"
  fi
else
  echo "  el namespace $NS no existía"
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
echo "OK: limpieza del lab 03 completada."
echo "NO se tocaron: monitoring, Gitea, argocd, ESO ni otros namespaces."
