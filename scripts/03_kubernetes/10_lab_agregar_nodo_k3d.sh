#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-add-node"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > deploy-spread.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-add-node
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-spread
  namespace: taskflow-add-node
spec:
  replicas: 6
  selector:
    matchLabels:
      app: web-spread
  template:
    metadata:
      labels:
        app: web-spread
    spec:
      containers:
        - name: nginx
          image: nginx:1.25-alpine
          resources:
            requests:
              cpu: 20m
              memory: 32Mi
EOF

cat << 'EOF' > deploy-pin-nodo-nuevo.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-pin
  namespace: taskflow-add-node
spec:
  replicas: 2
  selector:
    matchLabels:
      app: web-pin
  template:
    metadata:
      labels:
        app: web-pin
    spec:
      # etiqueta que VOS le ponés al nodo nuevo en el paso 3
      nodeSelector:
        tf.lab/nodo: "extra"
      containers:
        - name: nginx
          image: nginx:1.25-alpine
          resources:
            requests:
              cpu: 20m
              memory: 32Mi
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Agregar un nodo a un cluster k3d, labels, cordon y drain):"
echo "0. Precondición: cluster k3d 'tf-lab' corriendo y kubectl apuntando a él"
echo "   (k3d cluster list / kubectl config use-context k3d-tf-lab)"
echo "1. Estado inicial (1 server + agents que tengas):"
echo "   k3d node list"
echo "   kubectl get nodes -o wide"
echo "2. AGREGAR UN NODO WORKER al cluster existente:"
echo "   k3d node create tf-lab-agent-extra --cluster tf-lab --role agent --wait"
echo "   # k3d levanta otro contenedor Docker y lo une al cluster con el token del server"
echo "   kubectl get nodes -w    # aparece k3d-tf-lab-agent-extra-0 NotReady -> Ready"
echo "3. Etiquetá el nodo nuevo y verificalo:"
echo "   kubectl label node k3d-tf-lab-agent-extra-0 tf.lab/nodo=extra"
echo "   kubectl get nodes -L tf.lab/nodo"
echo "4. Escalá una app y mirá cómo se reparte entre los nodos:"
echo "   kubectl apply -f deploy-spread.yaml"
echo "   kubectl -n taskflow-add-node get pods -o wide"
echo "5. Forzá pods al nodo nuevo con nodeSelector + label:"
echo "   kubectl apply -f deploy-pin-nodo-nuevo.yaml"
echo "   kubectl -n taskflow-add-node get pods -l app=web-pin -o wide"
echo "6. CORDON: nadie nuevo agenda ahí (los pods actuales siguen):"
echo "   kubectl cordon k3d-tf-lab-agent-extra-0"
echo "   kubectl get nodes    # Ready,SchedulingDisabled"
echo "7. DRAIN: desalojá sus pods (mantenimiento del nodo):"
echo "   kubectl drain k3d-tf-lab-agent-extra-0 --ignore-daemonsets --delete-emptydir-data --force"
echo "   kubectl -n taskflow-add-node get pods -o wide"
echo "   # web-pin queda Pending: su nodeSelector sólo admite el nodo acordonado"
echo "8. UNCORDON: el nodo vuelve a recibir pods:"
echo "   kubectl uncordon k3d-tf-lab-agent-extra-0"
echo "   kubectl -n taskflow-add-node get pods -l app=web-pin -o wide"
echo "9. Baja del nodo (lo hace el cleanup del ejercicio):"
echo "   k3d node delete k3d-tf-lab-agent-extra-0"
echo "================================================================="
