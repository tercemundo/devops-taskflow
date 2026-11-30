#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 04: dry-run, manifiestos y kubectl diff
# Módulo: 03_kubernetes
#
# Uso: bash soluciones/03_kubernetes/04_lab_dryrun_y_manifiestos.answers.sh
# Requisitos: kubectl y un clúster accesible por el kubeconfig activo.
# Crea: namespace taskflow-dryrun y sus recursos; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/03_kubernetes/04_lab_dryrun_y_manifiestos.sh"
WORK_DIR="/tmp/lab-k8s-dryrun"
NS="taskflow-dryrun"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/deployment.yaml" || ! -f "$WORK_DIR/service.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

assert_absent() { # $1 = tipo, $2 = nombre
  local object
  object="$(kubectl -n "$NS" get "$1" "$2" --ignore-not-found=true -o name)"
  [[ -z "$object" ]] || die "$1/$2 ya existe; el dry-run no sería una prueba válida"
}

ready_endpoints() {
  local ips
  ips="$(kubectl -n "$NS" get endpoints taskflow-web-svc \
    -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
  if [[ -z "${ips//[[:space:]]/}" ]]; then
    printf '0\n'
  else
    wc -w <<<"$ips"
  fi
}

wait_for_endpoints() { # $1 = cantidad esperada, $2 = timeout en segundos
  local expected="$1" timeout="$2" current=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    current="$(ready_endpoints)"
    (( current == expected )) && return 0
    sleep 3
  done
  printf '  Timeout: endpoints ready=%s, esperados=%s\n' "$current" "$expected" >&2
  return 1
}

step "Paso 1 — namespace y baseline vacía para una prueba repetible"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
# Sólo se reinician los dos objetos de este lab si quedaron de una ejecución previa.
kubectl -n "$NS" delete deployment/taskflow-web service/taskflow-web-svc \
  --ignore-not-found=true --wait=true --timeout=120s
assert_absent deployment taskflow-web
assert_absent service taskflow-web-svc

step "Paso 2 — kubectl create con dry-run=client y dry-run=server"
kubectl -n "$NS" create deployment taskflow-web \
  --image=nginx:1.27-alpine --replicas=2 --dry-run=client -o yaml \
  > create-client-deployment.yaml
kubectl -n "$NS" create deployment taskflow-web \
  --image=nginx:1.27-alpine --replicas=2 --dry-run=server -o yaml \
  > create-server-deployment.yaml
kubectl -n "$NS" create service clusterip taskflow-web-svc \
  --tcp=80:80 --dry-run=client -o yaml > create-client-service.yaml
kubectl -n "$NS" create service clusterip taskflow-web-svc \
  --tcp=80:80 --dry-run=server -o yaml > create-server-service.yaml
assert_absent deployment taskflow-web
assert_absent service taskflow-web-svc
ok "create client/server dry-run no persistió el Deployment ni el Service"

step "Paso 3 — apply dry-run, validación y defaulting del apiserver"
kubectl apply -f deployment.yaml --dry-run=client -o yaml > apply-client-deployment.yaml
kubectl apply -f service.yaml --dry-run=client -o yaml > apply-client-service.yaml
kubectl apply -f deployment.yaml --dry-run=server -o yaml > apply-server-deployment.yaml
kubectl apply -f service.yaml --dry-run=server -o yaml > apply-server-service.yaml
assert_absent deployment taskflow-web
assert_absent service taskflow-web-svc

SERVER_DEFAULTING_OK=0
if grep -q 'progressDeadlineSeconds:' apply-server-deployment.yaml \
  && grep -q 'revisionHistoryLimit:' apply-server-deployment.yaml \
  && grep -q 'restartPolicy: Always' apply-server-deployment.yaml \
  && grep -q 'dnsPolicy: ClusterFirst' apply-server-deployment.yaml; then
  SERVER_DEFAULTING_OK=1
fi
printf '  Valores completados por el servidor (extracto):\n'
grep -E 'progressDeadlineSeconds:|revisionHistoryLimit:|restartPolicy:|dnsPolicy:' \
  apply-server-deployment.yaml | sed 's/^/    /' || true
DRY_RUNS_NON_PERSISTENT=1

step "Paso 4 — aplicación real y endpoints"
kubectl apply -f deployment.yaml -f service.yaml
kubectl -n "$NS" rollout status deployment/taskflow-web --timeout=240s
wait_for_endpoints 2 90 || die "el Service no reunió los 2 endpoints ready"
INITIAL_ENDPOINTS="$(ready_endpoints)"
kubectl -n "$NS" get deploy,pods,service,endpoints -o wide

step "Paso 5 — kubectl diff sin cambios: se espera exit 0"
DIFF_CLEAN_RC=0
KUBECTL_EXTERNAL_DIFF= kubectl diff -f deployment.yaml -f service.yaml \
  > diff-sin-cambios.txt 2>&1 || DIFF_CLEAN_RC=$?
if [[ -s diff-sin-cambios.txt ]]; then
  sed 's/^/    /' diff-sin-cambios.txt
else
  echo "    (sin diferencias)"
fi
echo "  Código de salida: $DIFF_CLEAN_RC"

step "Paso 6 — diff con 3 réplicas: se espera exit 1, sin aplicar el cambio"
sed 's/^  replicas: 2$/  replicas: 3/' deployment.yaml > deployment-3-replicas.yaml
grep -q '^  replicas: 3$' deployment-3-replicas.yaml \
  || die "no se pudo generar el manifiesto temporal de 3 réplicas"
DIFF_CHANGED_RC=0
KUBECTL_EXTERNAL_DIFF= kubectl diff -f deployment-3-replicas.yaml \
  > diff-con-cambios.txt 2>&1 || DIFF_CHANGED_RC=$?
sed 's/^/    /' diff-con-cambios.txt
echo "  Código de salida: $DIFF_CHANGED_RC"
echo "  Un código >1 sería un error de kubectl/diff, no una diferencia declarada."

step "Paso 7 — restaurar el manifiesto fuente y verificar 2 réplicas"
# diff no modifica el clúster. Reaplicar la fuente deja explícita la reconciliación
# incluso si alguien cambió las réplicas por fuera del flujo mientras se inspeccionaba.
kubectl apply -f deployment.yaml -f service.yaml
kubectl -n "$NS" rollout status deployment/taskflow-web --timeout=240s
wait_for_endpoints 2 90 || die "el estado final no conservó los 2 endpoints"
FINAL_REPLICAS="$(kubectl -n "$NS" get deploy taskflow-web -o jsonpath='{.spec.replicas}')"
FINAL_READY="$(kubectl -n "$NS" get deploy taskflow-web -o jsonpath='{.status.readyReplicas}')"
FINAL_ENDPOINTS="$(ready_endpoints)"
SOURCE_TWO_OK=0
grep -q '^  replicas: 2$' deployment.yaml && SOURCE_TWO_OK=1
kubectl -n "$NS" get deploy taskflow-web -o wide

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

check_eq "create/apply dry-run no persistieron objetos" "$DRY_RUNS_NON_PERSISTENT" "1"
check_eq "server dry-run aplicó defaulting y validación" "$SERVER_DEFAULTING_OK" "1"
check_eq "la aplicación real produjo 2 endpoints" "$INITIAL_ENDPOINTS" "2"
check_eq "diff sin cambios devolvió 0" "$DIFF_CLEAN_RC" "0"
check_eq "diff con diferencias devolvió 1" "$DIFF_CHANGED_RC" "1"
check_eq "el YAML fuente conserva 2 réplicas" "$SOURCE_TWO_OK" "1"
check_eq "el Deployment final desea 2 réplicas" "$FINAL_REPLICAS" "2"
check_eq "el Deployment final tiene 2 réplicas listas" "$FINAL_READY" "2"
check_eq "el Service final conserva 2 endpoints" "$FINAL_ENDPOINTS" "2"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
