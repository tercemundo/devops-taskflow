#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Observabilidad 07: OpenTelemetry, trazas y Tempo
# Módulo: 09_observabilidad
#
# Borra SOLO taskflow-obs-tracing, su cliente temporal, el ConfigMap propio
# grafana-datasource-taskflow-obs07-tempo y /tmp/lab-observabilidad-tracing.
# NUNCA borra ni reinicia Tempo, Grafana, sus Services o datasources ajenos.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-observabilidad-tracing"
NS="taskflow-obs-tracing"
HELPER="taskflow-obs07-client"
DS_NAME="grafana-datasource-taskflow-obs07-tempo"
MONITORING_NS="monitoring"
EXPECTED_LAB="/tmp/lab-observabilidad-tracing"
EXPECTED_NS="taskflow-obs-tracing"
EXPECTED_HELPER="taskflow-obs07-client"
EXPECTED_DS="grafana-datasource-taskflow-obs07-tempo"
EXPECTED_MONITORING_NS="monitoring"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" \
  && "$HELPER" == "$EXPECTED_HELPER" && "$DS_NAME" == "$EXPECTED_DS" \
  && "$MONITORING_NS" == "$EXPECTED_MONITORING_NS" && "$LAB" != "/" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada: $NS / $DS_NAME / $LAB" >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

NS_EXISTS=0
NS_SAFE=0
DS_EXISTS=0
DS_SAFE=0
CLEANUP_FAILED=0
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    NS_EXISTS=1
    NS_OWNER="$(kubectl get namespace "$NS" \
      -o jsonpath='{.metadata.labels.app\.kubernetes\.io/part-of}' 2>/dev/null || true)"
    if [[ "$NS_OWNER" == "taskflow-obs07" ]]; then
      NS_SAFE=1
    fi
  fi
  if kubectl -n "$MONITORING_NS" get configmap "$DS_NAME" >/dev/null 2>&1; then
    DS_EXISTS=1
    DS_OWNER="$(kubectl -n "$MONITORING_NS" get configmap "$DS_NAME" \
      -o jsonpath='{.metadata.labels.app\.kubernetes\.io/part-of}' 2>/dev/null || true)"
    DS_LABEL="$(kubectl -n "$MONITORING_NS" get configmap "$DS_NAME" \
      -o jsonpath='{.metadata.labels.grafana_datasource}' 2>/dev/null || true)"
    if [[ "$DS_OWNER" == "taskflow-obs07" && "$DS_LABEL" == "1" ]]; then
      DS_SAFE=1
    fi
  fi
fi

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if (( NS_EXISTS && NS_SAFE )); then
    echo "  1) namespace $NS y todo su contenido:"
    kubectl get all,configmap -n "$NS" -o wide 2>/dev/null || true
    if kubectl -n "$NS" get pod "$HELPER" >/dev/null 2>&1; then
      echo "     helper temporal incluido: pod/$HELPER"
    fi
  elif (( NS_EXISTS )); then
    echo "  1) namespace $NS -> SIN label de propiedad taskflow-obs07; NO se borrará"
    CLEANUP_FAILED=1
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi

  if (( DS_EXISTS && DS_SAFE )); then
    echo "  2) ConfigMap propio $MONITORING_NS/$DS_NAME (sin volcar datos):"
    kubectl -n "$MONITORING_NS" get configmap "$DS_NAME" --show-labels
  elif (( DS_EXISTS )); then
    echo "  2) ConfigMap $MONITORING_NS/$DS_NAME -> labels inesperados; NO se borrará"
    CLEANUP_FAILED=1
  else
    echo "  2) ConfigMap $MONITORING_NS/$DS_NAME -> no existe (ya limpio)"
  fi
else
  echo "  1) namespace $NS -> no se pudo verificar (kubectl/clúster no disponible)"
  echo "  2) ConfigMap $MONITORING_NS/$DS_NAME -> no se pudo verificar"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  3) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  3) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  if (( NS_EXISTS && NS_SAFE )); then
    echo "Eliminando helper $NS/$HELPER (si todavía existe)..."
    kubectl -n "$NS" delete pod "$HELPER" \
      --ignore-not-found=true --wait=true --timeout=60s
    echo "Eliminando namespace $NS y sus recursos..."
    kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=180s
    if kubectl get namespace "$NS" >/dev/null 2>&1; then
      echo "ERROR: el namespace $NS todavía existe" >&2
      CLEANUP_FAILED=1
    fi
  fi
  if (( DS_EXISTS && DS_SAFE )); then
    echo "Eliminando únicamente el datasource propio $MONITORING_NS/$DS_NAME..."
    kubectl -n "$MONITORING_NS" delete configmap "$DS_NAME" \
      --ignore-not-found=true --wait=true --timeout=60s
    if kubectl -n "$MONITORING_NS" get configmap "$DS_NAME" >/dev/null 2>&1; then
      echo "ERROR: el ConfigMap propio $DS_NAME todavía existe" >&2
      CLEANUP_FAILED=1
    fi
  fi
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

if (( CLEANUP_FAILED )); then
  echo "ERROR: limpieza incompleta; los objetos con labels inesperados no fueron tocados." >&2
  exit 1
fi
if (( CLUSTER_OK )); then
  echo "OK: limpieza del ejercicio completada."
else
  echo "OK: limpieza local completada; el clúster no estuvo disponible para verificar recursos."
fi
echo "NO se tocaron Tempo, Grafana, otros datasources ni recursos ajenos de monitoring."
