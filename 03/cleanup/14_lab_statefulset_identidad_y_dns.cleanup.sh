#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 15: StatefulSet, identidad y DNS
# Módulo: 03_kubernetes
#
# Borra SOLO taskflow-sts (StatefulSet, Service, Pods y PVC de volumeClaimTemplates)
# y /tmp/lab-k8s-sts. Verifica el reclaim Delete del PV de un PVC del lab sin
# borrar PVs manualmente.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-k8s-sts"
NS="taskflow-sts"
PVC_NAME="www-web-sts-0"
EXPECTED_LAB="/tmp/lab-k8s-sts"
EXPECTED_NS="taskflow-sts"
EXPECTED_PVC="www-web-sts-0"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" \
  && "$PVC_NAME" == "$EXPECTED_PVC" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada: $NS / $LAB / $PVC_NAME" >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

PV_NAME=""
PV_RECLAIM=""
PV_ASSOCIATED=0
if (( CLUSTER_OK )) && kubectl get namespace "$NS" >/dev/null 2>&1; then
  PV_NAME="$(kubectl -n "$NS" get pvc "$PVC_NAME" \
    -o jsonpath='{.spec.volumeName}' 2>/dev/null || true)"
  if [[ -n "$PV_NAME" ]] && kubectl get pv "$PV_NAME" >/dev/null 2>&1; then
    CLAIM_NS="$(kubectl get pv "$PV_NAME" -o jsonpath='{.spec.claimRef.namespace}')"
    CLAIM_NAME="$(kubectl get pv "$PV_NAME" -o jsonpath='{.spec.claimRef.name}')"
    if [[ "$CLAIM_NS" == "$NS" && "$CLAIM_NAME" == "$PVC_NAME" ]]; then
      PV_ASSOCIATED=1
      PV_RECLAIM="$(kubectl get pv "$PV_NAME" \
        -o jsonpath='{.spec.persistentVolumeReclaimPolicy}')"
    else
      echo "AVISO: $PV_NAME no coincide con $NS/$PVC_NAME; no se lo considera del lab."
      PV_NAME=""
    fi
  fi
fi

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  1) namespace $NS y todo su contenido (StatefulSet, Service, Pods y PVC):"
    kubectl get all,pvc,pod -n "$NS" -o wide 2>/dev/null || true
    if (( PV_ASSOCIATED )); then
      echo "     PV asociado al PVC del lab (no se borra manualmente):"
      kubectl get pv "$PV_NAME" 2>/dev/null || true
    fi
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
  echo "Eliminando namespace $NS (StatefulSet, Service, Pods y PVC incluidos)..."
  kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=240s
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "ERROR: el namespace $NS todavía existe" >&2
    exit 1
  fi
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

CLEANUP_FAILED=0
if (( CLUSTER_OK && PV_ASSOCIATED )); then
  if [[ "$PV_RECLAIM" == "Delete" ]]; then
    echo "Esperando que el aprovisionador elimine el PV $PV_NAME (reclaim Delete)..."
    deadline=$((SECONDS + 120))
    while kubectl get pv "$PV_NAME" >/dev/null 2>&1; do
      if (( SECONDS >= deadline )); then
        break
      fi
      sleep 3
    done
    if kubectl get pv "$PV_NAME" >/dev/null 2>&1; then
      echo "ERROR: el PV asociado $PV_NAME sigue existiendo; revisá el aprovisionador." >&2
      echo "No se ejecutó ningún borrado manual del PV." >&2
      CLEANUP_FAILED=1
    else
      echo "OK: el PV asociado $PV_NAME fue reclamado y eliminado."
    fi
  else
    echo "AVISO: el PV asociado $PV_NAME tiene reclaim '${PV_RECLAIM:-desconocida}'."
    echo "No se borra manualmente; puede quedar Released y requiere revisión del administrador."
  fi
fi

if (( CLEANUP_FAILED )); then
  exit 1
fi
echo "OK: limpieza del ejercicio completada."
echo "NO se tocaron otros namespaces, PVs ajenos ni archivos del curso."
