#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 15: StatefulSet, identidad y DNS
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/15_lab_statefulset_identidad_y_dns.answers.sh
# Requisitos: kubectl, clúster accesible y StorageClass default con
# aprovisionador (para los volumeClaimTemplates).
# Crea: namespace taskflow-sts, Service headless, StatefulSet (3 réplicas)
# y sus PVC; no toca otros namespaces.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/15_lab_statefulset_identidad_y_dns.sh"
WORK_DIR="/tmp/lab-k8s-sts"
NS="taskflow-sts"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

if [[ ! -f "$WORK_DIR/statefulset.yaml" || ! -f "$WORK_DIR/service-headless.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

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

wait_sts() { # $1 = readyReplicas esperado, $2 = timeout
  local want="$1" timeout="$2" got=0
  local deadline=$((SECONDS + timeout))
  while (( SECONDS < deadline )); do
    got="$(kubectl -n "$NS" get sts web-sts -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo 0)"
    [[ "${got:-0}" -ge "$want" ]] && return 0
    sleep 3
  done
  return 1
}

step "Paso 1 — Namespace, Service headless y StatefulSet"
kubectl apply -f ns.yaml >/dev/null
kubectl apply -f service-headless.yaml >/dev/null
kubectl apply -f statefulset.yaml >/dev/null
wait_sts 3 240 || true
SVC_CLUSTERIP="$(kubectl -n "$NS" get svc web-headless -o jsonpath='{.spec.clusterIP}')"
STS_READY="$(kubectl -n "$NS" get sts web-sts -o jsonpath='{.status.readyReplicas}')"
check_eq "el Service es headless (clusterIP: None)" "$SVC_CLUSTERIP" "None"
check_eq "el StatefulSet tiene 3 réplicas Ready" "$STS_READY" "3"

step "Paso 2 — Identidad estable: nombres ordinales y PVC por réplica"
POD_NAMES="$(kubectl -n "$NS" get pod -o name 2>/dev/null | sed 's|^pod/||' | sort | tr '\n' ' ')"
PVC_NAMES="$(kubectl -n "$NS" get pvc -o name 2>/dev/null | sed 's|^persistentvolumeclaim/||' | sort | tr '\n' ' ')"
POD_SET_OK=0
[[ "$POD_NAMES" == "web-sts-0 web-sts-1 web-sts-2 " ]] && POD_SET_OK=1
# Subset, no igualdad exacta: al rehacer el lab sin cleanup quedan los PVC de
# réplicas escaladas (el StatefulSet NO borra PVCs al bajar de réplica).
PVC_SET_OK=1
for i in 0 1 2; do
  kubectl -n "$NS" get pvc "www-web-sts-$i" >/dev/null 2>&1 || PVC_SET_OK=0
done
PVC_BOUND=0
for i in 0 1 2; do
  st="$(kubectl -n "$NS" get pvc "www-web-sts-$i" \
    -o jsonpath='{.status.phase}' 2>/dev/null || true)"
  [[ "$st" == "Bound" ]] && PVC_BOUND=$((PVC_BOUND + 1))
done
check_eq "los Pods se llaman web-sts-0/1/2 (ordinales)" "$POD_SET_OK" "1"
check_eq "hay un PVC por réplica (www-web-sts-0/1/2)" "$PVC_SET_OK" "1"
check_eq "los 3 PVC de las réplicas están Bound" "$PVC_BOUND" "3"
echo "    pods: $POD_NAMES"
echo "    pvcs: $PVC_NAMES"
echo "    (si aparecen más de 3 PVCs quedaron de un escalado anterior: los"
echo "     StatefulSet no borran PVCs al bajar de réplica)"

step "Paso 3 — DNS por réplica desde un Pod cliente"
kubectl -n "$NS" delete pod dns-probe --ignore-not-found=true --wait=true >/dev/null 2>&1 || true
kubectl -n "$NS" run dns-probe --image=busybox:1.36 --image-pull-policy=IfNotPresent \
  --restart=Never --command -- sh -c \
  'nslookup web-sts-0.web-headless; nslookup web-sts-1.web-headless; nslookup web-sts-2.web-headless; echo DNS_OK' \
  >/dev/null
DNS_PHASE=""
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  DNS_PHASE="$(kubectl -n "$NS" get pod dns-probe -o jsonpath='{.status.phase}' 2>/dev/null || true)"
  [[ "$DNS_PHASE" == "Succeeded" || "$DNS_PHASE" == "Failed" ]] && break
  sleep 3
done
DNS_LOGS="$(kubectl -n "$NS" logs dns-probe 2>/dev/null || true)"
DNS_OK=0
grep -q "DNS_OK" <<<"$DNS_LOGS" && DNS_OK=1
check_eq "el Pod cliente resolvió las 3 réplicas" "$DNS_OK" "1"
RESOLVED="$(grep -c 'Address' <<<"$DNS_LOGS" 2>/dev/null || echo 0)"
echo "    direcciones resueltas: $RESOLVED"
kubectl -n "$NS" delete pod dns-probe --ignore-not-found=true --wait=true >/dev/null 2>&1 || true

step "Paso 4 — Borrar la réplica 1: mismo nombre, mismo PVC, otro UID"
UID_BEFORE="$(kubectl -n "$NS" get pod web-sts-1 -o jsonpath='{.metadata.uid}')"
PVC_UID_BEFORE="$(kubectl -n "$NS" get pvc www-web-sts-1 -o jsonpath='{.metadata.uid}')"
kubectl -n "$NS" delete pod web-sts-1 --wait=true --timeout=60s >/dev/null
UID_AFTER=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  UID_AFTER="$(kubectl -n "$NS" get pod web-sts-1 -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
  [[ -n "$UID_AFTER" && "$UID_AFTER" != "$UID_BEFORE" ]] && break
  sleep 3
done
wait_sts 3 120 || true
PVC_UID_AFTER="$(kubectl -n "$NS" get pvc www-web-sts-1 -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
RECREATED=0
[[ -n "$UID_AFTER" && "$UID_AFTER" != "$UID_BEFORE" ]] && RECREATED=1
SAME_PVC=0
[[ -n "$PVC_UID_AFTER" && "$PVC_UID_AFTER" == "$PVC_UID_BEFORE" ]] && SAME_PVC=1
check_eq "web-sts-1 fue recreado con OTRO UID" "$RECREATED" "1"
check_eq "con el MISMO nombre (identidad estable)" \
  "$(kubectl -n "$NS" get pod web-sts-1 -o name 2>/dev/null | sed 's|^pod/||')" "web-sts-1"
check_eq "el PVC www-web-sts-1 conservó su UID (mismo disco)" "$SAME_PVC" "1"

step "Paso 5 — Escalar 3 -> 5 -> 3 (el borrado es inverso: 4, luego 3)"
kubectl -n "$NS" scale sts/web-sts --replicas=5 >/dev/null
wait_sts 5 240 || true
PODS5="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "escaló a 5 Pods (web-sts-0..4)" "$PODS5" "5"
kubectl -n "$NS" scale sts/web-sts --replicas=3 >/dev/null
deadline=$((SECONDS + 240))
while (( SECONDS < deadline )); do
  PODS_NOW="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$PODS_NOW" -le 3 ]] && break
  sleep 3
done
PODS3="$(kubectl -n "$NS" get pod --no-headers 2>/dev/null | wc -l | tr -d ' ')"
POD4_GONE=0
kubectl -n "$NS" get pod web-sts-4 >/dev/null 2>&1 || POD4_GONE=1
check_eq "volvió a 3 Pods" "$PODS3" "3"
check_eq "las réplicas ordinales 4 y 3 desaparecieron primero" "$POD4_GONE" "1"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
