#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 03: ConfigMaps, Secrets y volúmenes
# Módulo: 03_kubernetes
#
# Borra SOLO el namespace taskflow-cfg (incluido mariadb-secret) y
# /tmp/lab-k8s-config-secrets. NO TOCA otros recursos ni archivos del curso.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-k8s-config-secrets"
NS="taskflow-cfg"
EXPECTED_LAB="/tmp/lab-k8s-config-secrets"

[[ "$LAB" == "$EXPECTED_LAB" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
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
    echo "  1) namespace $NS y todo su contenido (incluido mariadb-secret):"
    kubectl get all,configmap,secret -n "$NS" -o wide 2>/dev/null || true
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
  echo "Eliminando namespace $NS (incluye Pod, ConfigMap y Secret)..."
  kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=180s
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza del ejercicio completada."
echo "NO se tocaron otros namespaces ni scripts/, soluciones/ o cleanup/."
