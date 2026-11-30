#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 09: MariaDB StatefulSet y persistencia
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/09_lab_mariadb_statefulset_y_pvc.answers.sh
# Requisitos: kubectl, clúster accesible y StorageClass default con aprovisionador.
# Crea: namespace taskflow-storage y sus recursos; no toca otros namespaces.
# Las contraseñas son ficticias y nunca se imprimen en la salida de este script.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/09_lab_mariadb_statefulset_y_pvc.sh"
WORK_DIR="/tmp/lab-k8s-storage"
NS="taskflow-storage"
PVC_NAME="data-mariadb-0"
DB_ROOT_PASSWORD="${LAB_DB_ROOT_PASSWORD:-Lab09-Root-Ficticia-NoUsar}"
DB_PASSWORD="${LAB_DB_PASSWORD:-Lab09-User-Ficticia-NoUsar}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/mariadb-service.yaml" \
  || ! -f "$WORK_DIR/mariadb-statefulset.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

# Recibe SQL como argumento; la contraseña se expande dentro del Pod y no se
# incluye en la línea de comandos del cliente ni en la salida del script.
mariadb_query() {
  local sql="$1"
  kubectl -n "$NS" exec mariadb-0 -- sh -c \
    'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb --host=127.0.0.1 --protocol=TCP --user=root --batch --skip-column-names --execute="$1"' \
    sh "$sql"
}

wait_for_new_pod() { # $1 = UID anterior, $2 = timeout
  local old_uid="$1" timeout="$2" current=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(kubectl -n "$NS" get pod mariadb-0 \
      -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
    if [[ -n "$current" && "$current" != "$old_uid" ]]; then
      printf '%s\n' "$current"
      return 0
    fi
    sleep 2
  done
  return 1
}

wait_for_tcp_query() { # $1 = timeout
  local timeout="$1"
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    # Ready por sí solo no basta durante el arranque temporal de la imagen.
    if mariadb_query "SELECT 1;" >/dev/null 2>&1; then
      return 0
    fi
    sleep 3
  done
  return 1
}

wait_for_stored_value() { # $1 = timeout
  local timeout="$1" current=""
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(mariadb_query \
      "SELECT valor FROM taskflow.persistence_demo WHERE valor = '$DEMO_VALUE' ORDER BY id DESC LIMIT 1;" \
      2>/dev/null || true)"
    if [[ "$current" == "$DEMO_VALUE" ]]; then
      printf '%s\n' "$current"
      return 0
    fi
    sleep 3
  done
  return 1
}

step "Paso 1 — namespace y Secret imperativo (valores ocultos)"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
# dry-run=client genera el objeto en el stream; no se guarda un Secret en disco.
kubectl -n "$NS" create secret generic mariadb-secret \
  --from-literal=root-password="$DB_ROOT_PASSWORD" \
  --from-literal=password="$DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
unset DB_ROOT_PASSWORD DB_PASSWORD
kubectl -n "$NS" get secret mariadb-secret

step "Paso 2 — Service headless, StatefulSet y PVC"
kubectl apply -f mariadb-service.yaml -f mariadb-statefulset.yaml
kubectl -n "$NS" rollout status statefulset/mariadb --timeout=420s
kubectl -n "$NS" wait --for=condition=Ready pod/mariadb-0 --timeout=300s
kubectl -n "$NS" get statefulset,pod,svc,pvc -o wide

POD_UID_BEFORE="$(kubectl -n "$NS" get pod mariadb-0 -o jsonpath='{.metadata.uid}')"
PVC_UID_BEFORE="$(kubectl -n "$NS" get pvc "$PVC_NAME" -o jsonpath='{.metadata.uid}')"
PV_NAME_BEFORE="$(kubectl -n "$NS" get pvc "$PVC_NAME" -o jsonpath='{.spec.volumeName}')"
[[ -n "$POD_UID_BEFORE" && -n "$PVC_UID_BEFORE" && -n "$PV_NAME_BEFORE" ]] \
  || die "no se pudieron obtener UID del Pod/PVC y nombre del PV"
PV_UID_BEFORE="$(kubectl get pv "$PV_NAME_BEFORE" -o jsonpath='{.metadata.uid}')"
[[ -n "$PV_UID_BEFORE" ]] || die "no se pudo obtener el UID del PV"
printf '  Pod UID inicial: %s\n  PVC: %s, UID: %s\n  PV: %s, UID: %s\n' \
  "$POD_UID_BEFORE" "$PVC_NAME" "$PVC_UID_BEFORE" "$PV_NAME_BEFORE" "$PV_UID_BEFORE"

step "Paso 3 — esperar SELECT 1 por TCP, crear la tabla e insertar"
TCP_QUERY_OK=0
if wait_for_tcp_query 120; then
  TCP_QUERY_OK=1
else
  die "MariaDB no aceptó un SELECT 1 autenticado por TCP dentro de 120 s"
fi
DEMO_VALUE="persistencia-$(date +%s)-$$"
mariadb_query "CREATE DATABASE IF NOT EXISTS taskflow; CREATE TABLE IF NOT EXISTS taskflow.persistence_demo (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, valor VARCHAR(100) NOT NULL); INSERT INTO taskflow.persistence_demo (valor) VALUES ('$DEMO_VALUE');"
VALUE_BEFORE="$(mariadb_query "SELECT valor FROM taskflow.persistence_demo WHERE valor = '$DEMO_VALUE' ORDER BY id DESC LIMIT 1;")"
[[ "$VALUE_BEFORE" == "$DEMO_VALUE" ]] || die "el dato insertado no pudo leerse antes de recrear el Pod"
INSERT_OK=1
printf '  Valor insertado y leído correctamente: %s\n' "$VALUE_BEFORE"

step "Paso 4 — borrar sólo mariadb-0 y esperar su recreación"
kubectl -n "$NS" delete pod mariadb-0 --wait=true --timeout=120s
if ! POD_UID_AFTER="$(wait_for_new_pod "$POD_UID_BEFORE" 120)"; then
  die "el StatefulSet no recreó mariadb-0 con un UID nuevo"
fi
kubectl -n "$NS" wait --for=condition=Ready pod/mariadb-0 --timeout=300s
kubectl -n "$NS" rollout status statefulset/mariadb --timeout=300s
printf '  Pod recreado: mariadb-0, UID nuevo: %s\n' "$POD_UID_AFTER"

step "Paso 5 — comprobar mismo PVC/PV y dato íntegro"
PVC_UID_AFTER="$(kubectl -n "$NS" get pvc "$PVC_NAME" -o jsonpath='{.metadata.uid}')"
PV_NAME_AFTER="$(kubectl -n "$NS" get pvc "$PVC_NAME" -o jsonpath='{.spec.volumeName}')"
PV_UID_AFTER=""
if [[ -n "$PV_NAME_AFTER" ]]; then
  PV_UID_AFTER="$(kubectl get pv "$PV_NAME_AFTER" -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
fi
DATA_INTACT_OK=0
VALUE_AFTER=""
if VALUE_AFTER="$(wait_for_stored_value 90)"; then
  DATA_INTACT_OK=1
fi
printf '  PVC UID después: %s\n  PV después: %s, UID: %s\n' \
  "$PVC_UID_AFTER" "$PV_NAME_AFTER" "$PV_UID_AFTER"
printf '  Valor recuperado después de recrear el Pod: %s\n' "${VALUE_AFTER:-<no recuperado>}"
RECLAIM_POLICY=""
if [[ -n "$PV_NAME_AFTER" ]]; then
  RECLAIM_POLICY="$(kubectl get pv "$PV_NAME_AFTER" \
    -o jsonpath='{.spec.persistentVolumeReclaimPolicy}' 2>/dev/null || true)"
fi
echo "  Reclaim policy del PV: ${RECLAIM_POLICY:-<no disponible>}"
kubectl -n "$NS" get statefulset,pod,pvc -o wide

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

SERVICE_CLUSTERIP="$(kubectl -n "$NS" get svc mariadb -o jsonpath='{.spec.clusterIP}')"
READY_REPLICAS="$(kubectl -n "$NS" get statefulset mariadb -o jsonpath='{.status.readyReplicas}')"
POD_RECREATED_OK=0
[[ -n "$POD_UID_AFTER" && "$POD_UID_AFTER" != "$POD_UID_BEFORE" ]] && POD_RECREATED_OK=1
SAME_PVC_OK=0
[[ -n "$PVC_UID_AFTER" && "$PVC_UID_AFTER" == "$PVC_UID_BEFORE" ]] && SAME_PVC_OK=1
SAME_PV_OK=0
[[ -n "$PV_UID_AFTER" && "$PV_NAME_AFTER" == "$PV_NAME_BEFORE" \
  && "$PV_UID_AFTER" == "$PV_UID_BEFORE" ]] && SAME_PV_OK=1

check_eq "el Service mariadb es headless" "$SERVICE_CLUSTERIP" "None"
check_eq "el StatefulSet tiene 1 réplica Ready" "$READY_REPLICAS" "1"
check_eq "SELECT 1 autenticado por TCP funcionó antes del insert" "$TCP_QUERY_OK" "1"
check_eq "la tabla aceptó el insert inicial" "$INSERT_OK" "1"
check_eq "mariadb-0 fue recreado con otro UID" "$POD_RECREATED_OK" "1"
check_eq "el PVC conservó su UID" "$SAME_PVC_OK" "1"
check_eq "el PV conservó nombre y UID" "$SAME_PV_OK" "1"
check_eq "el dato sobrevivió a la recreación del Pod" "$DATA_INTACT_OK" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
