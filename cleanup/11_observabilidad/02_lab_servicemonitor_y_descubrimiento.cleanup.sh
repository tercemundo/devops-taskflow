#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02: ServiceMonitor y descubrimiento real
# Módulo: 11_observabilidad
#
# Borra SOLO los objetos identificados con taskflow.io/lab=observabilidad-02,
# el namespace taskflow-obs-scrape y /tmp/lab-observabilidad-scrape.
# NUNCA borra ni reconfigura Prometheus, Alertmanager, Grafana o Loki.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-observabilidad-scrape"
NS="taskflow-obs-scrape"
MONITORING_NS="monitoring"
SM_NAME="taskflow-scrape-discovery"
HELPER="taskflow-scrape-loadgen"
OWNER="observabilidad-02"
EXPECTED_LAB="/tmp/lab-observabilidad-scrape"
EXPECTED_NS="taskflow-obs-scrape"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada: $NS / $LAB" >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

owner_label() { # $1=namespace, $2=kind, $3=nombre
  kubectl -n "$1" get "$2" "$3" \
    -o jsonpath='{.metadata.labels.taskflow\.io/lab}' 2>/dev/null || true
}

delete_owned() { # $1=namespace, $2=kind, $3=nombre
  local namespace="$1" kind="$2" name="$3" actual_owner=""
  if ! kubectl -n "$namespace" get "$kind" "$name" >/dev/null 2>&1; then
    echo "  $kind $namespace/$name -> no existe (ya limpio)"
    return 0
  fi
  actual_owner="$(owner_label "$namespace" "$kind" "$name")"
  if [[ "$actual_owner" != "$OWNER" ]]; then
    echo "ERROR: $kind $namespace/$name no tiene la guarda taskflow.io/lab=$OWNER; no se borra." >&2
    return 1
  fi
  echo "Eliminando $kind $namespace/$name ..."
  kubectl -n "$namespace" delete "$kind" "$name" --ignore-not-found=true \
    --wait=true --timeout=120s
  if kubectl -n "$namespace" get "$kind" "$name" >/dev/null 2>&1; then
    echo "ERROR: $kind $namespace/$name todavía existe" >&2
    return 1
  fi
}

FAILED=0
NS_OWNED=0

echo "OBJETOS A ELIMINAR (exclusivos de este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    NS_ACTUAL_OWNER="$(kubectl get namespace "$NS" \
      -o jsonpath='{.metadata.labels.taskflow\.io/lab}' 2>/dev/null || true)"
    if [[ "$NS_ACTUAL_OWNER" == "$OWNER" ]]; then
      NS_OWNED=1
      echo "  1) namespace $NS y todo su contenido:"
      kubectl -n "$NS" get all,configmap -o wide 2>/dev/null || true
    else
      echo "ERROR: namespace $NS sin la guarda de propiedad $OWNER; no se tocará." >&2
      FAILED=1
    fi
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi
  echo "  2) ServiceMonitor $MONITORING_NS/$SM_NAME"
else
  echo "  Recursos del clúster -> no verificables (kubectl/clúster no disponible)"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  3) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  3) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  delete_owned "$MONITORING_NS" servicemonitor "$SM_NAME" || FAILED=1
  if (( NS_OWNED )); then
    delete_owned "$NS" pod "$HELPER" || FAILED=1
    echo "Eliminando namespace $NS (incluye Deployment, Service, ConfigMap y Pods)..."
    kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=240s || FAILED=1
    if kubectl get namespace "$NS" >/dev/null 2>&1; then
      echo "ERROR: el namespace $NS todavía existe" >&2
      FAILED=1
    fi
  fi
fi

if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

if (( FAILED )); then
  echo "Limpieza incompleta: se preservaron objetos sin guarda o hubo un error." >&2
  exit 1
fi
echo "OK: limpieza del ejercicio completada."
echo "NO se tocó el stack compartido ni otros namespaces o archivos del curso."
