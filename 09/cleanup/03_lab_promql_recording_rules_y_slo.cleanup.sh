#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Observabilidad 03: PromQL, recording rules y SLO
# Módulo: 09_observabilidad
#
# Borra SOLO taskflow-obs-slo, el ServiceMonitor/PrometheusRule propios y
# /tmp/lab-observabilidad-slo. No toca el stack ni otros recursos de monitoring.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-observabilidad-slo"
EXPECTED_LAB="/tmp/lab-observabilidad-slo"
NS="taskflow-obs-slo"
EXPECTED_NS="taskflow-obs-slo"
MON_NS="monitoring"
RULE="taskflow-slo-rules"
SERVICEMONITOR="taskflow-slo-app"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" \
  && "$MON_NS" == "monitoring" && "$RULE" == "taskflow-slo-rules" \
  && "$SERVICEMONITOR" == "taskflow-slo-app" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada." >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  1) namespace $NS y todo su contenido:"
    kubectl get all -n "$NS" -o wide 2>/dev/null || true
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi
  echo "  2) PrometheusRule $MON_NS/$RULE y ServiceMonitor $MON_NS/$SERVICEMONITOR"
  kubectl -n "$MON_NS" get prometheusrule "$RULE" servicemonitor "$SERVICEMONITOR" \
    2>/dev/null || true
  echo "  3) ningún port-forward ni helper persistente pertenece a este lab"
else
  echo "  1) namespace $NS -> no se pudo verificar (kubectl/clúster no disponible)"
  echo "  2) $RULE y $SERVICEMONITOR -> no se pudieron verificar"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  4) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  4) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  if kubectl get namespace "$MON_NS" >/dev/null 2>&1 \
    && kubectl get crd prometheusrules.monitoring.coreos.com >/dev/null 2>&1; then
    echo "Eliminando sólo PrometheusRule $MON_NS/$RULE..."
    kubectl -n "$MON_NS" delete prometheusrule "$RULE" \
      --ignore-not-found=true --wait=true --timeout=90s
  fi
  if kubectl get namespace "$MON_NS" >/dev/null 2>&1 \
    && kubectl get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1; then
    echo "Eliminando sólo ServiceMonitor $MON_NS/$SERVICEMONITOR..."
    kubectl -n "$MON_NS" delete servicemonitor "$SERVICEMONITOR" \
      --ignore-not-found=true --wait=true --timeout=90s
  fi
  echo "Eliminando namespace $NS y esperando su desaparición..."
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
echo "NO se tocaron otros namespaces, alertas, silencios, reglas ni el stack."
