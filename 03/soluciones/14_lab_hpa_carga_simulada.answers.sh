#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 14: HPA con carga simulada
# Módulo: 03_kubernetes
#
# Uso: bash 03/soluciones/14_lab_hpa_carga_simulada.answers.sh
# Requisitos: kubectl, clúster accesible y metrics-server instalado
# (kubectl top nodes tiene que funcionar antes de correr este script).
# Crea: namespace taskflow-hpa, Deployment, Service y HPA; no toca otros
# namespaces. La carga se genera con un Pod temporal de BusyBox.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/14_lab_hpa_carga_simulada.sh"
WORK_DIR="/tmp/lab-k8s-hpa"
NS="taskflow-hpa"
LOAD_SECONDS=90

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl no está instalado o no está en PATH"
kubectl cluster-info >/dev/null 2>&1 || die "kubectl no puede conectarse al clúster"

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

step "Paso 1 — Métricas del clúster (metrics-server)"
if ! kubectl top nodes >/dev/null 2>&1; then
  die "kubectl top nodes no funciona: metrics-server no está instalado o no está listo"
fi
NODES_WITH_METRICS="$(kubectl top nodes --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "kubectl top nodes devuelve métricas de los nodos" \
  "$([[ "$NODES_WITH_METRICS" -ge 1 ]] && echo 1 || echo 0)" "1"
echo "    nodos con métricas: $NODES_WITH_METRICS"

if [[ ! -f "$WORK_DIR/hpa.yaml" || ! -f "$WORK_DIR/deployment.yaml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 2 — Deployment, Service y HPA (autoscaling/v2)"
kubectl apply -f ns.yaml >/dev/null
kubectl apply -f deployment.yaml >/dev/null
kubectl apply -f service.yaml >/dev/null
kubectl -n "$NS" rollout status deployment/hpa-web --timeout=300s >/dev/null
kubectl apply -f hpa.yaml >/dev/null
DEPLOY_READY="$(kubectl -n "$NS" get deployment hpa-web -o jsonpath='{.status.readyReplicas}')"
HPA_MIN="$(kubectl -n "$NS" get hpa hpa-web -o jsonpath='{.spec.minReplicas}')"
HPA_MAX="$(kubectl -n "$NS" get hpa hpa-web -o jsonpath='{.spec.maxReplicas}')"
HPA_KIND="$(kubectl -n "$NS" get hpa hpa-web -o jsonpath='{.apiVersion}')"
check_eq "el Deployment tiene 1 réplica Ready" "$DEPLOY_READY" "1"
check_eq "el HPA declara minReplicas=1" "$HPA_MIN" "1"
check_eq "el HPA declara maxReplicas=5" "$HPA_MAX" "5"
check_eq "el HPA es autoscaling/v2" "$HPA_KIND" "autoscaling/v2"

step "Paso 3 — Esperar la primera medición de CPU"
# En autoscaling/v2 la CPU actual vive en status.currentMetrics (no en currentCPU).
CURRENT_CPU=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  CURRENT_CPU="$(kubectl -n "$NS" get hpa hpa-web \
    -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' \
    2>/dev/null || true)"
  [[ -n "$CURRENT_CPU" ]] && break
  sleep 5
done
check_eq "el HPA ya midió la CPU actual de la réplica" \
  "$([[ -n "$CURRENT_CPU" ]] && echo 1 || echo 0)" "1"
echo "    CPU actual: ${CURRENT_CPU:-desconocida}%"

step "Paso 4 — Carga simulada: $LOAD_SECONDS s de requests contra el Service"
# Un Pod temporal genera la carga en segundo plano; no bloquea la terminal.
# date +%s en vez de SECONDS: el shell del contenedor es BusyBox/dash, sin SECONDS.
kubectl -n "$NS" delete pod carga --ignore-not-found=true --wait=true >/dev/null 2>&1 || true
kubectl -n "$NS" run carga --image=busybox:1.36 --image-pull-policy=IfNotPresent \
  --restart=Never --labels=app=carga -- \
  sh -c "end=\$(( \$(date +%s) + $LOAD_SECONDS )); while [ \$(date +%s) -lt \$end ]; do wget -q -O- http://hpa-web-svc >/dev/null 2>&1 || true; done; echo 'carga terminada'" \
  >/dev/null
# Polling propio de la fase (más robusto que kubectl wait acá):
CARGA_PHASE=""
deadline=$((SECONDS + LOAD_SECONDS + 180))
while (( SECONDS < deadline )); do
  CARGA_PHASE="$(kubectl -n "$NS" get pod carga -o jsonpath='{.status.phase}' 2>/dev/null || true)"
  [[ "$CARGA_PHASE" == "Succeeded" ]] && break
  sleep 5
done
echo "    fase final del Pod de carga: ${CARGA_PHASE:-desconocida}"
LOAD_LOGS="$(kubectl -n "$NS" logs carga 2>/dev/null || true)"
# Reintento: el kubelet puede tardar un instante en servir los logs.
if ! grep -q "carga terminada" <<<"$LOAD_LOGS"; then
  sleep 5
  LOAD_LOGS="$(kubectl -n "$NS" logs carga 2>/dev/null || true)"
fi
LOAD_OK=0
grep -q "carga terminada" <<<"$LOAD_LOGS" && LOAD_OK=1
check_eq "el Pod de carga corrió hasta el final" "$LOAD_OK" "1"
if (( ! LOAD_OK )); then
  echo "    diagnóstico: fase=$CARGA_PHASE logs='${LOAD_LOGS:-<vacíos>}'"
  kubectl -n "$NS" describe pod carga 2>/dev/null | tail -8 | sed 's/^/    /'
fi

step "Paso 5 — El HPA escaló por la carga"
SCALED=0
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  DESIRED="$(kubectl -n "$NS" get hpa hpa-web \
    -o jsonpath='{.status.desiredReplicas}' 2>/dev/null || echo 0)"
  if [[ "${DESIRED:-0}" -ge 2 ]]; then
    SCALED=1
    break
  fi
  sleep 5
done
echo "    desiredReplicas observado: ${DESIRED:-0}"
# El HPA pide las réplicas; el Deployment tarda en ponerlas Ready: esperar el rollout.
if (( SCALED )); then
  kubectl -n "$NS" rollout status deployment/hpa-web --timeout=180s >/dev/null 2>&1 || true
fi
DESIRED="$(kubectl -n "$NS" get hpa hpa-web -o jsonpath='{.status.desiredReplicas}')"
READY_AFTER="$(kubectl -n "$NS" get deployment hpa-web -o jsonpath='{.status.readyReplicas}')"
PODS_AFTER="$(kubectl -n "$NS" get pod -l app=hpa-web --no-headers 2>/dev/null | wc -l | tr -d ' ')"
check_eq "el HPA pidió al menos 2 réplicas" "$SCALED" "1"
check_eq "desiredReplicas >= 2" "$([[ "${DESIRED:-0}" -ge 2 ]] && echo 1 || echo 0)" "1"
check_eq "el Deployment llegó a tener >= 2 réplicas Ready" \
  "$([[ "${READY_AFTER:-0}" -ge 2 ]] && echo 1 || echo 0)" "1"
check_eq "hay >= 2 Pods del Deployment" \
  "$([[ "$PODS_AFTER" -ge 2 ]] && echo 1 || echo 0)" "1"
echo "    desired=$DESIRED ready=$READY_AFTER pods=$PODS_AFTER"

step "Paso 6 — Estado del HPA (para el scale-down hay que esperar el cooldown)"
kubectl -n "$NS" get hpa
echo "    (al dejar la carga, el HPA baja de vuelta a minReplicas tras el"
echo "     período de estabilización de scale-down, por defecto 5 minutos)"

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"
