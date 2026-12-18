#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 03 (07_hashicorp_vault): Vault en k8s + External Secrets
# Módulo: 07_hashicorp_vault
#
# ORDEN CRÍTICO (aprendido en las pruebas):
#   1. Borrar los ExternalSecret/ClusterSecretStore PRIMERO: tienen el
#      finalizer externalsecret-cleanup, que sólo lo remueve el controlador
#      de ESO. Si se desinstala ESO antes, el namespace queda colgado en
#      Terminating (probado) y hay que sacar el finalizer a mano.
#   2. Desinstalar external-secrets (Helm) y borrar su namespace.
#   3. Desinstalar vault (Helm) y borrar su namespace (el PVC data-vault-0
#      y el storage con los secretos se van con él).
#   4. Borrar namespaces de la app y el cross-ns.
#   5. Borrar los CRDs de ESO SÓLO si pertenecen a la release de este lab.
#   6. Borrar /tmp/lab-infra-vault-eso (token, init, manifiestos).
#
# Requiere VAULT_CLEANUP_CONFIRM=taskflow-vault-eso para los borrados del
# cluster. Sin el token sólo lista lo que haría. NO toca otros namespaces ni
# releases de otros labs.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-vault-eso"
EXPECTED_LAB="/tmp/lab-infra-vault-eso"
OWNER="03_lab_external_secrets_vault"
VAULT_NS="taskflow-vault"
ESO_NS="taskflow-eso"
APP_NS="taskflow-eso-app"
CROSS_NS="taskflow-eso-cross"
ESO_RELEASE="external-secrets"
CONFIRM_TOKEN="taskflow-vault-eso"
TOOLS_DIR="/home/devops/devops-taskflow-tools"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

for bin in kubectl helm; do
  command -v "$bin" >/dev/null 2>&1 || {
    [[ -x "$TOOLS_DIR/bin/$bin" ]] && export PATH="$TOOLS_DIR/bin:$PATH" || die "falta $bin"; }
done
[[ -n "${KUBECONFIG:-}" ]] || export KUBECONFIG="$TOOLS_DIR/kubeconfig"

# ---------------------------------------------------------------------------
listado() {
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - ExternalSecret(s) en $APP_NS y $CROSS_NS (con sus Secret target)"
  echo "  - SecretStore vault-backend ($APP_NS) y ClusterSecretStore"
  echo "  - release Helm $ESO_RELEASE + namespace $ESO_NS"
  echo "  - release Helm vault + namespace $VAULT_NS (PVC data-vault-0 incluido)"
  echo "  - namespaces $APP_NS y $CROSS_NS"
  echo "  - CRDs de external-secrets.io (sólo si los instaló esta release)"
  echo "  - directorio $LAB (token de Vault e init)"
}

if [[ "${VAULT_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  listado
  echo
  echo "AVISO: sin el token no se borra nada. Volvé a correr con:"
  echo "       VAULT_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "==> Limpieza confirmada ($CONFIRM_TOKEN)"

# --- 1. ExternalSecrets y stores (el finalizador exige ESO vivo) ------------
delete_es() {  # delete_es <ns> <name>
  if kubectl get externalsecret "$2" -n "$1" >/dev/null 2>&1; then
    kubectl delete externalsecret "$2" -n "$1" --wait=true --timeout=60s >/dev/null 2>&1 \
      || {
        echo "  AVISO: $2 en $1 quedó pegado por el finalizer; se quita a mano"
        kubectl patch externalsecret "$2" -n "$1" --type merge \
          -p '{"metadata":{"finalizers":[]}}' >/dev/null 2>&1 || true
      }
    echo "  ExternalSecret $2 ($1) eliminado"
  fi
}
echo "==> 1. ExternalSecrets (antes de desinstalar ESO: su finalizer lo remueve el controlador)"
delete_es "$APP_NS" app-config
delete_es "$APP_NS" orphan-config
delete_es "$CROSS_NS" cross-config
# Cualquier otro ExternalSecret que el ejercicio haya dejado en estos ns.
for es in $(kubectl get externalsecret -n "$APP_NS" -o name 2>/dev/null | awk -F/ '{print $2}'); do
  delete_es "$APP_NS" "$es"
done
for es in $(kubectl get externalsecret -n "$CROSS_NS" -o name 2>/dev/null | awk -F/ '{print $2}'); do
  delete_es "$CROSS_NS" "$es"
done

if kubectl get clustersecretstore vault-cluster-backend >/dev/null 2>&1; then
  kubectl delete clustersecretstore vault-cluster-backend --wait=true --timeout=60s >/dev/null 2>&1 || true
  echo "  ClusterSecretStore vault-cluster-backend eliminado"
fi
if kubectl get secretstore vault-backend -n "$APP_NS" >/dev/null 2>&1; then
  kubectl delete secretstore vault-backend -n "$APP_NS" >/dev/null 2>&1 || true
  echo "  SecretStore vault-backend eliminado"
fi

# --- 2. Desinstalar External Secrets ---------------------------------------
echo "==> 2. Desinstalar $ESO_RELEASE (Helm)"
if helm status "$ESO_RELEASE" -n "$ESO_NS" >/dev/null 2>&1; then
  helm uninstall "$ESO_RELEASE" -n "$ESO_NS" --wait --timeout 180s >/dev/null 2>&1 \
    || helm uninstall "$ESO_RELEASE" -n "$ESO_NS" >/dev/null 2>&1 || true
  echo "  release $ESO_RELEASE desinstalada"
else
  echo "  release $ESO_RELEASE no estaba"
fi

# --- 3. Desinstalar Vault ---------------------------------------------------
echo "==> 3. Desinstalar vault (Helm)"
if helm status vault -n "$VAULT_NS" >/dev/null 2>&1; then
  helm uninstall vault -n "$VAULT_NS" >/dev/null 2>&1 || true
  echo "  release vault desinstalada (el PVC data-vault-0 se borra con el namespace)"
else
  echo "  release vault no estaba"
fi

# --- 4. Namespaces ----------------------------------------------------------
echo "==> 4. Namespaces del lab"
for ns in "$CROSS_NS" "$APP_NS" "$ESO_NS" "$VAULT_NS"; do
  if kubectl get ns "$ns" >/dev/null 2>&1; then
    if [[ "$(kubectl get ns "$ns" -o jsonpath='{.metadata.labels.taskflow\.io/lab-owner}' 2>/dev/null || true)" == "$OWNER" ]] \
       || [[ "$ns" == "$CROSS_NS" ]]; then
      kubectl delete ns "$ns" --wait=true --timeout=180s >/dev/null 2>&1 || true
      echo "  $ns: eliminado"
    else
      echo "  AVISO: $ns no tiene la marca del lab; NO se borra"
    fi
  fi
done

# --- 5. CRDs de ESO (sólo si los instaló esta release) ----------------------
echo "==> 5. CRDs de external-secrets.io"
for crd in $(kubectl get crd -o name 2>/dev/null | grep 'external-secrets.io' | awk -F/ '{print $2}'); do
  rel="$(kubectl get crd "$crd" -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-name}' 2>/dev/null || true)"
  if [[ "$rel" == "$ESO_RELEASE" ]]; then
    kubectl delete crd "$crd" --ignore-not-found >/dev/null 2>&1 || true
    echo "  $crd eliminado (release $ESO_RELEASE)"
  else
    echo "  $crd se conserva (release: ${rel:-ninguna})"
  fi
done

# --- 6. Escenario local -----------------------------------------------------
echo "==> 6. Escenario local"
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  rm -rf -- "$LAB"
  echo "  $LAB eliminado (token, init y manifiestos)"
else
  echo "  $LAB no existía"
fi

echo
echo "OK: limpieza completada."
echo "NO se tocaron: otros namespaces, releases de otros labs, ni el binario cacheado."
