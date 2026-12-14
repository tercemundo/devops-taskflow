#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 16: DaemonSet (agente por nodo)
# Módulo: 03_kubernetes
#
# Borra SOLO taskflow-daemonset y /tmp/lab-k8s-daemonset, y también el
# directorio hostPath /var/log/taskflow-agent en los nodos del clúster.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-k8s-daemonset"
NS="taskflow-daemonset"
HOST_DIR="/var/log/taskflow-agent"
EXPECTED_LAB="/tmp/lab-k8s-daemonset"
EXPECTED_NS="taskflow-daemonset"
EXPECTED_HOST_DIR="/var/log/taskflow-agent"

[[ "$LAB" == "$EXPECTED_LAB" && "$NS" == "$EXPECTED_NS" \
  && "$HOST_DIR" == "$EXPECTED_HOST_DIR" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se borra nada: $NS / $LAB / $HOST_DIR" >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

NODES=()
if (( CLUSTER_OK )); then
  mapfile -t NODES < <(kubectl get nodes -o name 2>/dev/null \
    | sed 's|^node/||' || true)
fi

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  1) namespace $NS y todo su contenido:"
    kubectl get all,ds,pod -n "$NS" -o wide 2>/dev/null || true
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
if (( ${#NODES[@]} )); then
  echo "  3) directorio hostPath $HOST_DIR en los nodos del clúster:"
  for n in "${NODES[@]}"; do
    if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' \
        | grep -qx "$n"; then
      docker exec "$n" sh -c "ls -la $HOST_DIR 2>/dev/null || echo '(no existe en $n)'" \
        | sed "s|^|       [$n] |"
    else
      echo "       [$n] (no se pudo verificar sin docker)"
    fi
  done
fi
echo

if (( CLUSTER_OK )); then
  echo "Eliminando namespace $NS (DaemonSet y Pods incluidos)..."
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

echo "Eliminando el directorio hostPath $HOST_DIR en los nodos..."
for n in "${NODES[@]}"; do
  if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' \
      | grep -qx "$n"; then
    docker exec "$n" sh -c "rm -rf -- $HOST_DIR" \
      && echo "  OK: $n -> $HOST_DIR eliminado" \
      || echo "  AVISO: no se pudo eliminar en $n"
  else
    echo "  AVISO: nodo $n no accesible vía docker; revisá $HOST_DIR manualmente."
  fi
done

echo "OK: limpieza del ejercicio completada."
echo "NO se tocaron otros namespaces, nodos ni archivos del curso."
