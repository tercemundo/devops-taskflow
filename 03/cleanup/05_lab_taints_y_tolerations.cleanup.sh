#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 05: taints y tolerations
# Módulo: 03_kubernetes
#
# Borra SOLO taskflow-taints, /tmp/lab-k8s-taints y, en los nodos con la marca
# tf-lab/taints-target=true, el taint exacto del lab y esa label. Conserva todas
# las demás labels y taints. No drena ni apaga nodos.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-k8s-taints"
NS="taskflow-taints"
EXPECTED_LAB="/tmp/lab-k8s-taints"

[[ "$LAB" == "$EXPECTED_LAB" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

LAB_NODES=()
if (( CLUSTER_OK )); then
  mapfile -t LAB_NODES < <(kubectl get nodes \
    --selector='tf-lab/taints-target=true' --sort-by=.metadata.name \
    -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
fi

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  1) namespace $NS y todo su contenido:"
    kubectl get all -n "$NS" -o wide 2>/dev/null || true
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi
  if (( ${#LAB_NODES[@]} > 0 )); then
    echo "  2) en los nodos marcados (${LAB_NODES[*]}):"
    echo "     taint tf-lab/dedicated=special:NoSchedule y label tf-lab/taints-target"
  else
    echo "  2) nodos marcados por el lab -> no existe ninguno (ya limpio)"
  fi
else
  echo "  1) namespace $NS -> no se pudo verificar (kubectl/clúster no disponible)"
  echo "  2) labels/taints de nodos -> no se pudieron verificar"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  3) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  3) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  echo "Eliminando namespace $NS (incluye Deployments, Pods y ReplicaSets)..."
  kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=180s

  for node in "${LAB_NODES[@]}"; do
    # La consulta evita errores si el cleanup ya quitó el taint y exige también
    # value=special para no borrar un taint ajeno con la misma key.
    LAB_TAINT="$(kubectl get node "$node" --ignore-not-found=true \
      -o go-template='{{range .spec.taints}}{{if and (eq .key "tf-lab/dedicated") (eq .value "special") (eq .effect "NoSchedule")}}{{.key}}{{end}}{{end}}')"
    if [[ -n "$LAB_TAINT" ]]; then
      echo "Quitando únicamente el taint del lab en $node ..."
      kubectl taint node "$node" tf-lab/dedicated:NoSchedule-
    fi

    MARK="$(kubectl get node "$node" --ignore-not-found=true \
      -o go-template='{{if .metadata.labels}}{{index .metadata.labels "tf-lab/taints-target"}}{{end}}')"
    if [[ "$MARK" == "true" ]]; then
      echo "Quitando únicamente la label del lab en $node ..."
      kubectl label node "$node" tf-lab/taints-target-
    fi
  done
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "Eliminando $LAB ..."
  rm -rf -- "$LAB"
fi

echo "OK: limpieza del ejercicio completada."
echo "NO se tocaron otras labels, otros taints, otros namespaces ni archivos del curso."
