#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 10: agregar un nodo a k3d + cordon/drain
# Módulo: 03_kubernetes
#
# POLÍTICA: borra TODO lo generado por ESTE ejercicio
#   - namespace taskflow-add-node (web-spread, web-pin y sus pods)
#   - label tf.lab/nodo del nodo extra
#   - el nodo worker agregado: k3d node delete k3d-tf-lab-agent-extra-0
#   - /tmp/lab-k8s-add-node (deploy-spread.yaml, deploy-pin-nodo-nuevo.yaml)
# NO TOCA: el server, el agent original, otros namespaces ni los .sh/.md del
# curso. OJO: el lab 07 necesita dos agents; si vas a hacerlo, dejá el nodo.
# ============================================================================
set -euo pipefail
export PATH="/tmp/opencode/bin:$PATH"

LAB="/tmp/lab-k8s-add-node"
NS="taskflow-add-node"
NEW_NODE="k3d-tf-lab-agent-extra-0"

case "$LAB" in
  /tmp/lab-k8s-*) ;;
  *) echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1 ;;
esac

echo "OBJETOS A ELIMINAR (todos generados por este ejercicio)"
kubectl get ns "$NS" >/dev/null 2>&1 && kubectl get all -n "$NS" --no-headers 2>/dev/null | sed 's/^/  /' || echo "  namespace $NS -> no existe (ya limpio)"
docker inspect "$NEW_NODE" >/dev/null 2>&1 && echo "  nodo k3d: $NEW_NODE ($(docker inspect --format '{{.State.Status}}' "$NEW_NODE"))" || echo "  nodo $NEW_NODE -> no existe"
[[ -e "$LAB" ]] && echo "  directorio: $LAB" || echo "  $LAB -> no existe"
echo "  NOTA: el lab 07 (nodes/affinity/drain) necesita dos agents; borrar este"
echo "        nodo lo deja con uno solo."
echo

# 1) namespace del ejercicio
kubectl delete ns "$NS" --ignore-not-found --wait=true
# 2) nodo: primero uncordon por si quedó acordonado, luego fuera del cluster
if kubectl get node "$NEW_NODE" >/dev/null 2>&1; then
  kubectl uncordon "$NEW_NODE" >/dev/null 2>&1 || true
  kubectl label node "$NEW_NODE" tf.lab/nodo- >/dev/null 2>&1 || true
fi
if docker inspect "$NEW_NODE" >/dev/null 2>&1; then
  echo "Eliminando nodo $NEW_NODE del cluster k3d ..."
  k3d node delete "$NEW_NODE"
fi
[[ -e "$LAB" ]] && { echo "Eliminando $LAB ..."; rm -rf -- "$LAB"; } || true

echo "OK: limpieza completada."
echo "NO se tocaron: el server, el agent original ni el material del curso."
