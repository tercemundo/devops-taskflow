#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Observabilidad 05: Loki, LogQL y métricas de logs
#
# Borra SOLO taskflow-obs-logs (app y helper propio) y
# /tmp/lab-observabilidad-loki. No modifica Loki, Grafana ni monitoring.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-observabilidad-loki"
EXPECTED_LAB="/tmp/lab-observabilidad-loki"
NS="taskflow-obs-logs"
EXPECTED_NS="taskflow-obs-logs"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada: $NS / $LAB" >&2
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
    echo "  1) namespace $NS y todo su contenido (incluye el helper taskflow-loki-client):"
    kubectl get all,configmap -n "$NS" -o wide 2>/dev/null || true
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi
else
  echo "  1) namespace $NS -> no se pudo verificar (kubectl/clúster no disponible)"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  2) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  2) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  echo "Eliminando namespace $NS (app y helpers propios)..."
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
echo "NO se tocaron monitoring, Loki, otros namespaces ni otros laboratorios."
