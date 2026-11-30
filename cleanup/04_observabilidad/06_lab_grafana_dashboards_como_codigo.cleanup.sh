#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Observabilidad 06: Grafana dashboards como código
#
# Borra SOLO el ConfigMap taskflow-obs06-dashboard, el namespace propio
# taskflow-obs-dashboards y /tmp/lab-observabilidad-grafana. El sidecar retira
# el dashboard provisionado taskflow-obs06 al desaparecer su ConfigMap.
# NO borra otros ConfigMaps ni dashboards, ni modifica los servicios compartidos.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-observabilidad-grafana"
EXPECTED_LAB="/tmp/lab-observabilidad-grafana"
NS="taskflow-obs-dashboards"
EXPECTED_NS="taskflow-obs-dashboards"
DASHBOARD_CM="taskflow-obs06-dashboard"
EXPECTED_DASHBOARD_CM="taskflow-obs06-dashboard"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" \
  && "$DASHBOARD_CM" == "$EXPECTED_DASHBOARD_CM" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada" >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl -n "$NS" get configmap "$DASHBOARD_CM" >/dev/null 2>&1; then
    echo "  1) ConfigMap $NS/$DASHBOARD_CM (origen del UID taskflow-obs06)"
    kubectl -n "$NS" get configmap "$DASHBOARD_CM" --show-labels
  else
    echo "  1) ConfigMap $NS/$DASHBOARD_CM -> no existe (ya limpio)"
  fi
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  2) namespace $NS y sus recursos de app/helper:"
    kubectl get all,servicemonitor,configmap -n "$NS" -o wide 2>/dev/null || true
  else
    echo "  2) namespace $NS -> no existe (ya limpio)"
  fi
else
  echo "  1) ConfigMap y namespace propios -> no verificables (kubectl/clúster no disponible)"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  3) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  3) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  # Primero desaparece la fuente: el sidecar de Grafana elimina su provisioning.
  # No se usa un selector global grafana_dashboard=1 ni una API DELETE de dashboards.
  echo "Eliminando únicamente ConfigMap $NS/$DASHBOARD_CM ..."
  kubectl -n "$NS" delete configmap "$DASHBOARD_CM" \
    --ignore-not-found=true --wait=true --timeout=60s

  echo "Eliminando namespace propio $NS (Deployment, Service, ServiceMonitor y helper)..."
  kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=180s
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "ERROR: el namespace $NS todavía existe" >&2
    exit 1
  fi
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza del ejercicio completada."
echo "La retirada del UID taskflow-obs06 por el sidecar puede tardar un ciclo de sincronización."
echo "NO se tocaron otros dashboards, ConfigMaps, monitoring ni otros laboratorios."
