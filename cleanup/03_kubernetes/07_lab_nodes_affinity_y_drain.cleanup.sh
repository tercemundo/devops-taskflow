#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Ejercicio 07: nodes, afinidad y drain selectivo
# Módulo: 03_kubernetes
#
# Borra SOLO taskflow-nodes y /tmp/lab-k8s-nodes. Quita tf-lab/pin y
# tf-lab/worker en nodos del lab. Sólo hace uncordon del nodo cuyo cordon
# quedó registrado por una ejecución interrumpida; nunca toca taints.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-k8s-nodes"
NS="taskflow-nodes"
EXPECTED_LAB="/tmp/lab-k8s-nodes"
NODE_A_FILE="$LAB/node-a"
NODE_B_FILE="$LAB/node-b"
CORDON_FILE="$LAB/cordoned-by-lab"
NODE_A_STATE=""
NODE_B_STATE=""
DRAIN_NODE=""
LAB_NODES=()

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}

valid_node_name() {
  [[ "$1" =~ ^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$ ]]
}

add_lab_node() {
  local candidate="$1" existing
  [[ -n "$candidate" ]] || return 0
  valid_node_name "$candidate" || die "nombre de nodo inválido en estado del lab: $candidate"
  for existing in "${LAB_NODES[@]}"; do
    [[ "$existing" == "$candidate" ]] && return 0
  done
  LAB_NODES+=("$candidate")
}

if [[ -f "$NODE_A_FILE" ]]; then
  IFS= read -r NODE_A_STATE < "$NODE_A_FILE"
  add_lab_node "$NODE_A_STATE"
fi
if [[ -f "$NODE_B_FILE" ]]; then
  IFS= read -r NODE_B_STATE < "$NODE_B_FILE"
  add_lab_node "$NODE_B_STATE"
fi
if [[ -f "$CORDON_FILE" ]]; then
  IFS= read -r DRAIN_NODE < "$CORDON_FILE"
  valid_node_name "$DRAIN_NODE" || die "nombre inválido en $CORDON_FILE"
  [[ -n "$NODE_A_STATE" && "$DRAIN_NODE" == "$NODE_A_STATE" ]] \
    || die "el marcador de cordon no coincide con NODE_A; no se hará uncordon"
fi

CLUSTER_OK=0
if command -v kubectl >/dev/null 2>&1 \
  && kubectl cluster-info >/dev/null 2>&1; then
  CLUSTER_OK=1
fi

# Sin clúster no se puede confirmar ni revertir un cordon. Conservar el estado
# permite reintentar luego; borrarlo dejaría un nodo afectado sin referencia.
if (( ! CLUSTER_OK )) && [[ -f "$CORDON_FILE" ]]; then
  die "clúster no disponible y hay un cordon del lab pendiente; se conserva $LAB"
fi

if (( CLUSTER_OK )); then
  # Los selectores exactos recuperan nodos aunque falte el estado local. Los
  # archivos node-a/node-b, si existen, ya agregaron los nodos elegidos.
  MARKED_WORKERS="$(kubectl get nodes -l 'tf-lab/worker=true' --sort-by=.metadata.name \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}')" \
    || die "no se pudieron listar nodos con tf-lab/worker"
  MARKED_PINS="$(kubectl get nodes -l 'tf-lab/pin=target' --sort-by=.metadata.name \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\n"}}{{end}}{{end}}')" \
    || die "no se pudieron listar nodos con tf-lab/pin"
  while IFS= read -r node; do
    add_lab_node "$node"
  done <<<"$MARKED_WORKERS"
  while IFS= read -r node; do
    add_lab_node "$node"
  done <<<"$MARKED_PINS"
fi

echo "OBJETOS A ELIMINAR O RESTAURAR (todos generados por este ejercicio)"
if (( CLUSTER_OK )); then
  if kubectl get namespace "$NS" >/dev/null 2>&1; then
    echo "  1) namespace $NS y todo su contenido:"
    kubectl get all -n "$NS" -o wide 2>/dev/null || true
  else
    echo "  1) namespace $NS -> no existe (ya limpio)"
  fi
  if [[ -n "$DRAIN_NODE" ]]; then
    echo "  2) uncordon de $DRAIN_NODE (cordon registrado por este lab)"
  else
    echo "  2) uncordon -> no hay cordon del lab pendiente"
  fi
  if (( ${#LAB_NODES[@]} > 0 )); then
    echo "  3) quitar sólo tf-lab/pin y tf-lab/worker en: ${LAB_NODES[*]}"
  else
    echo "  3) labels de nodos -> no se encontraron marcas del lab"
  fi
else
  echo "  1) namespace $NS -> no se pudo verificar (kubectl/clúster no disponible)"
  echo "  2) labels/cordon de nodos -> no se pudieron verificar"
fi
if [[ -e "$LAB" || -L "$LAB" ]]; then
  echo "  4) directorio $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  find "$LAB" -maxdepth 2 | sed 's/^/       /'
else
  echo "  4) directorio $LAB -> no existe (ya limpio)"
fi
echo

if (( CLUSTER_OK )); then
  step "Eliminar namespace $NS y esperar su desaparición"
  kubectl delete namespace "$NS" --ignore-not-found=true --wait=true --timeout=180s

  if [[ -n "$DRAIN_NODE" ]]; then
    step "Revertir únicamente el cordon registrado en $DRAIN_NODE"
    if kubectl get node "$DRAIN_NODE" >/dev/null 2>&1; then
      kubectl uncordon "$DRAIN_NODE"
    else
      echo "  Nodo $DRAIN_NODE ya no existe; no se ejecuta uncordon."
    fi
  fi

  step "Quitar únicamente las dos labels del lab"
  for node in "${LAB_NODES[@]}"; do
    if ! kubectl get node "$node" >/dev/null 2>&1; then
      echo "  Nodo $node ya no existe; se omiten sus labels."
      continue
    fi
    existing_lab_labels="$(kubectl get node "$node" \
      -o go-template='{{range $key, $value := .metadata.labels}}{{if or (eq $key "tf-lab/pin") (eq $key "tf-lab/worker")}}{{$key}}{{"\n"}}{{end}}{{end}}')" \
      || die "no se pudieron inspeccionar las labels de $node"
    while IFS= read -r key; do
      case "$key" in
        tf-lab/pin|tf-lab/worker)
          kubectl label node "$node" "${key}-"
          ;;
      esac
    done <<<"$existing_lab_labels"
  done
fi

if [[ -e "$LAB" || -L "$LAB" ]]; then
  step "Eliminar $LAB"
  rm -rf -- "$LAB"
fi

echo "OK: limpieza del ejercicio completada."
echo "NO se tocaron taints, otras labels, otros nodos ni otros namespaces."
