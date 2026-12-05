#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 03 (09_hashicorp_vault): Vault en Kubernetes + External
#           Secrets Operator
# Módulo: 09_hashicorp_vault
#
# ORDEN (crítico, en este orden exacto):
#   1. Borrar los ExternalSecret / ClusterExternalSecret y esperar a que los
#      finalizers terminen. Si se desinstala ESO antes, los namespaces quedan
#      colgados en Terminating porque nadie limpia esos finalizers.
#   2. Borrar SecretStore / ClusterSecretStore propios del lab.
#   3. Desinstalar el chart external-secrets y borrar los CRDs de
#      external-secrets.io (cluster-scoped: sobreviven al helm uninstall).
#   4. Desinstalar el chart vault.
#   5. Borrar los namespaces del lab (sólo si llevan la marca de propiedad).
#   6. Borrar /tmp/lab-infra-vault-eso (llaves y token incluidos).
#
# Sin VAULT_CLEANUP_CONFIRM=taskflow-vault-eso NO se toca el cluster: sólo se
# muestra qué se eliminaría. NO toca monitoring, kube-system, k3d, ni otros
# namespaces.
# ============================================================================
set -uo pipefail

LAB="/tmp/lab-infra-vault-eso"
EXPECTED_LAB="/tmp/lab-infra-vault-eso"
OWNER="03_lab_external_secrets_vault"
CONFIRM_TOKEN="taskflow-vault-eso"
VAULT_NS="taskflow-vault"
ESO_NS="taskflow-eso"
APP_NS="taskflow-eso-app"
TOOLS_DIR="/home/devops/devops-taskflow-tools"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || die "ruta inesperada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

command -v kubectl >/dev/null 2>&1 || export PATH="$TOOLS_DIR/bin:$PATH"
command -v helm   >/dev/null 2>&1 || export PATH="$TOOLS_DIR/bin:$PATH"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
command -v helm    >/dev/null 2>&1 || die "falta helm"
[[ -n "${KUBECONFIG:-}" ]] || export KUBECONFIG="$TOOLS_DIR/kubeconfig"

# Un namespace es "nuestro" sólo si lleva la marca de este lab.
ns_is_ours() {  # ns_is_ours <ns>
  local ns="$1" lbl
  kubectl get ns "$ns" >/dev/null 2>&1 || return 1
  lbl="$(kubectl get ns "$ns" -o jsonpath='{.metadata.labels.taskflow\.io/lab-owner}' 2>/dev/null || true)"
  [[ "$lbl" == "$OWNER" ]]
}

# --- Sin token: sólo mostrar el plan ---------------------------------------
if [[ "${VAULT_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
  echo "OBJETOS QUE SE ELIMINARÍAN (exclusivos de este ejercicio)"
  echo "  - ExternalSecret / ClusterExternalSecret de $APP_NS (y sus Secrets)"
  echo "  - SecretStore / ClusterSecretStore del lab"
  echo "  - release Helm external-secrets ($ESO_NS) + CRDs external-secrets.io"
  echo "  - release Helm vault ($VAULT_NS) + su PVC"
  echo "  - namespaces $APP_NS, $ESO_NS, $VAULT_NS (sólo si llevan la marca)"
  echo "  - directorio $LAB (unseal key + root token + token de la app)"
  echo
  echo "ESTADO ACTUAL"
  if kubectl get ns "$VAULT_NS" >/dev/null 2>&1; then
    echo "  releases:"
    helm list -n "$VAULT_NS" 2>/dev/null | sed 's/^/    /'
    helm list -n "$ESO_NS" 2>/dev/null | sed 's/^/    /'
  else
    echo "  (los namespaces del lab no existen)"
  fi
  [[ -e "$LAB" ]] && echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo
  echo "AVISO: no se borra nada sin confirmación."
  echo "       Volvé a correr con: VAULT_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
  exit 0
fi

echo "Confirmado con VAULT_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
echo

# --- 1. ExternalSecret primero (finalizers de ESO) --------------------------
echo "==> 1. Borrar ExternalSecret / ClusterExternalSecret"
# Se borran ANTES de desinstalar ESO: si no, los finalizers quedan huérfanos.
for ns in "$APP_NS" "$VAULT_NS" "$ESO_NS"; do
  kubectl get ns "$ns" >/dev/null 2>&1 || continue
  kubectl delete externalsecret --all -n "$ns" --ignore-not-found --timeout=120s 2>/dev/null || true
  kubectl delete clusterexternalsecret --all --ignore-not-found --timeout=120s 2>/dev/null || true
done
kubectl delete clusterexternalsecret --all --ignore-not-found 2>/dev/null || true
echo "  OK: ExternalSecret eliminados"

# --- 2. Stores --------------------------------------------------------------
echo "==> 2. Borrar SecretStore / ClusterSecretStore"
for ns in "$APP_NS" "$VAULT_NS"; do
  kubectl get ns "$ns" >/dev/null 2>&1 || continue
  kubectl delete secretstore --all -n "$ns" --ignore-not-found 2>/dev/null || true
done
kubectl delete clustersecretstore --all --ignore-not-found 2>/dev/null || true
echo "  OK: stores eliminados"

# --- 3. ESO ----------------------------------------------------------------
echo "==> 3. Desinstalar External Secrets Operator"
if helm status external-secrets -n "$ESO_NS" >/dev/null 2>&1; then
  helm uninstall external-secrets -n "$ESO_NS" --wait --timeout 180s 2>/dev/null || true
  echo "  OK: release external-secrets desinstalado"
else
  echo "  (release external-secrets no presente)"
fi
# Los CRDs son cluster-scoped: no se van con el helm uninstall.
if kubectl get crd 2>/dev/null | grep -q 'external-secrets.io'; then
  kubectl delete crd -l external-secrets.io/component=controller --ignore-not-found 2>/dev/null || true
  # Respaldo por nombre, por si el label no está en alguna versión del chart.
  for crd in $(kubectl get crd -o name 2>/dev/null | grep 'external-secrets.io' || true); do
    kubectl delete "$crd" --ignore-not-found --timeout=120s 2>/dev/null || true
  done
  echo "  OK: CRDs external-secrets.io eliminados"
else
  echo "  (sin CRDs external-secrets.io)"
fi

# --- 4. Vault --------------------------------------------------------------
echo "==> 4. Desinstalar Vault"
if helm status vault -n "$VAULT_NS" >/dev/null 2>&1; then
  helm uninstall vault -n "$VAULT_NS" --wait --timeout 180s 2>/dev/null || true
  echo "  OK: release vault desinstalado"
else
  echo "  (release vault no presente)"
fi
# El PVC lo crea el StatefulSet del chart: el uninstall no lo borra.
kubectl delete pvc -n "$VAULT_NS" -l app.kubernetes.io/instance=vault \
  --ignore-not-found --timeout=120s 2>/dev/null || true

# --- 5. Namespaces (sólo con la marca) -------------------------------------
echo "==> 5. Borrar namespaces del lab"
for ns in "$APP_NS" "$ESO_NS" "$VAULT_NS"; do
  if ! kubectl get ns "$ns" >/dev/null 2>&1; then
    echo "  $ns: no existe"
    continue
  fi
  if ! ns_is_ours "$ns"; then
    echo "  AVISO: $ns no lleva la marca de este lab; se preserva."
    continue
  fi
  kubectl delete ns "$ns" --timeout=180s 2>/dev/null || \
    echo "  AVISO: $ns no terminó de borrarse (revisar finalizers)"
  echo "  OK: $ns eliminado"
done

# --- 6. Directorio ---------------------------------------------------------
echo "==> 6. Borrar el escenario"
if [[ -e "$LAB" ]]; then
  if [[ -f "$LAB/.taskflow-lab-owner" ]] && \
     [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null)" == "$OWNER" ]]; then
    echo "  OBJETO A ELIMINAR"
    echo "    directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
    echo "    incluye:    unseal key + root token, token de la app y manifiestos"
    rm -rf -- "$LAB"
    echo "  OK: escenario eliminado"
  else
    echo "  AVISO: $LAB no tiene la marca $OWNER; se preserva."
  fi
else
  echo "  ($LAB no existe)"
fi

echo
echo "OK: limpieza completada."
echo "NO se tocó monitoring, kube-system, k3d ni otros módulos."
