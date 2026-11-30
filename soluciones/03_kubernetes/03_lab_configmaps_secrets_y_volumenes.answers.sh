#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 03: ConfigMaps, Secrets y volúmenes
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/03_lab_configmaps_secrets_y_volumenes.answers.sh
# Requisitos: kubectl y un clúster accesible por el kubeconfig activo.
# Crea: namespace taskflow-cfg y todos sus recursos; no toca otros namespaces.
# La contraseña es ficticia y nunca se imprime en la salida de este script.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/03_lab_configmaps_secrets_y_volumenes.sh"
WORK_DIR="/tmp/lab-k8s-config-secrets"
NS="taskflow-cfg"
DB_PASSWORD="${LAB_DB_PASSWORD:-S3cr3tP@ss2026}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/configmap-app.yaml" || ! -f "$WORK_DIR/pod-consumer.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — namespace y Secret imperativo"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
# dry-run + apply hace la respuesta idempotente sin guardar el Secret en un YAML.
kubectl -n "$NS" create secret generic mariadb-secret \
  --from-literal=password="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" get secret mariadb-secret

step "Paso 2 — ConfigMap y Pod consumidor"
kubectl apply -f configmap-app.yaml
# Es un Pod bare: recrearlo deja una baseline limpia de variables y volumen,
# y hace que la respuesta también funcione al ejecutarla más de una vez.
if kubectl -n "$NS" get pod taskflow-env-demo >/dev/null 2>&1; then
  kubectl -n "$NS" delete pod taskflow-env-demo --wait=true --timeout=120s
fi
kubectl apply -f pod-consumer.yaml
kubectl -n "$NS" wait --for=condition=Ready pod/taskflow-env-demo --timeout=240s
kubectl -n "$NS" get configmap,pod

step "Paso 3 — variables y archivo montado"
echo "  Datos relevantes de los logs (el valor del Secret se redacta):"
kubectl -n "$NS" logs taskflow-env-demo \
  | sed -E 's/^DB_PASSWORD=.*/DB_PASSWORD=<oculta>/' \
  | grep -E '^(APP_ENV=|AUDIT_URL=|DB_PASSWORD=|\[database\]|pool_size|timeout)'
APP_ENV="$(kubectl -n "$NS" exec taskflow-env-demo -- printenv APP_ENV)"
AUDIT_URL="$(kubectl -n "$NS" exec taskflow-env-demo -- printenv AUDIT_URL)"
DB_ACTUAL="$(kubectl -n "$NS" exec taskflow-env-demo -- printenv DB_PASSWORD)"
MOUNTED_BEFORE="$(kubectl -n "$NS" exec taskflow-env-demo -- cat /etc/taskflow/app.ini)"
printf '%s\n' "$MOUNTED_BEFORE" | sed 's/^/    /'
POD_UID_BEFORE="$(kubectl -n "$NS" get pod taskflow-env-demo -o jsonpath='{.metadata.uid}')"
RESTARTS_BEFORE="$(kubectl -n "$NS" get pod taskflow-env-demo \
  -o jsonpath='{.status.containerStatuses[0].restartCount}')"

step "Paso 4 — actualizar el ConfigMap y esperar la recarga del volumen"
kubectl -n "$NS" patch configmap taskflow-config --type merge \
  -p '{"data":{"app.ini":"[database]\npool_size = 50\ntimeout = 30\n"}}'
HOT_RELOAD_OK=0
MOUNTED_AFTER=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  MOUNTED_AFTER="$(kubectl -n "$NS" exec taskflow-env-demo \
    -- cat /etc/taskflow/app.ini 2>/dev/null || true)"
  if grep -q '^pool_size = 50$' <<<"$MOUNTED_AFTER"; then
    HOT_RELOAD_OK=1
    break
  fi
  sleep 5
done
printf '%s\n' "$MOUNTED_AFTER" | sed 's/^/    /'
(( HOT_RELOAD_OK == 1 )) || die "el archivo montado no se actualizó dentro de 180 s"
POD_UID_AFTER="$(kubectl -n "$NS" get pod taskflow-env-demo -o jsonpath='{.metadata.uid}')"
RESTARTS_AFTER="$(kubectl -n "$NS" get pod taskflow-env-demo \
  -o jsonpath='{.status.containerStatuses[0].restartCount}')"
APP_ENV_AFTER="$(kubectl -n "$NS" exec taskflow-env-demo -- printenv APP_ENV)"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check_eq() {
  local description="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s (esperado=%s, actual=%s)\n' \
      "$description" "$expected" "$actual"
    fail=1
  fi
}

SECRET_INJECTION_OK=0
[[ "$DB_ACTUAL" == "$DB_PASSWORD" ]] && SECRET_INJECTION_OK=1
MOUNT_BEFORE_OK=0
grep -q '^pool_size = 15$' <<<"$MOUNTED_BEFORE" && MOUNT_BEFORE_OK=1

check_eq "APP_ENV llegó desde envFrom" "$APP_ENV" "production"
check_eq "AUDIT_URL llegó desde envFrom" "$AUDIT_URL" "http://audit-worker:8001"
check_eq "DB_PASSWORD llegó desde el Secret (valor oculto)" "$SECRET_INJECTION_OK" "1"
check_eq "app.ini inició con pool_size = 15" "$MOUNT_BEFORE_OK" "1"
check_eq "el archivo montado se actualizó a pool_size = 50" "$HOT_RELOAD_OK" "1"
check_eq "la recarga no recreó el Pod" "$POD_UID_AFTER" "$POD_UID_BEFORE"
check_eq "la recarga no reinició el contenedor" "$RESTARTS_AFTER" "$RESTARTS_BEFORE"
check_eq "las variables de entorno no cambian en caliente" "$APP_ENV_AFTER" "production"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
