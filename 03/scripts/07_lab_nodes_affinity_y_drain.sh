#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-nodes"
EXPECTED_WORK_DIR="/tmp/lab-k8s-nodes"
NS="taskflow-nodes"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > web-pin.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-pin
  namespace: taskflow-nodes
  labels:
    lab: taskflow-nodes
    app: web-pin
spec:
  replicas: 2
  selector:
    matchLabels:
      app: web-pin
  template:
    metadata:
      labels:
        lab: taskflow-nodes
        app: web-pin
    spec:
      nodeSelector:
        tf-lab/pin: target
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

cat << 'EOF' > web-spread.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-spread
  namespace: taskflow-nodes
  labels:
    lab: taskflow-nodes
    app: web-spread
spec:
  replicas: 4
  selector:
    matchLabels:
      app: web-spread
  template:
    metadata:
      labels:
        lab: taskflow-nodes
        app: web-spread
    spec:
      nodeSelector:
        tf-lab/worker: "true"
      topologySpreadConstraints:
        - maxSkew: 1
          topologyKey: kubernetes.io/hostname
          whenUnsatisfiable: DoNotSchedule
          # Cada ReplicaSet distribuye su propia revisión; los Pods viejos de un
          # rolling update no distorsionan el cálculo al ser eliminados.
          matchLabelKeys:
            - pod-template-hash
          labelSelector:
            matchLabels:
              app: web-spread
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (nodeSelector, topologySpreadConstraints y drain selectivo):"
echo "1. Identifica dos agents Ready y schedulable. No uses control-plane ni nodos cordoned."
echo "2. Define NODE_A y NODE_B; etiqueta ambos con tf-lab/worker=true y solo A con tf-lab/pin=target."
echo "3. Crea el namespace $NS y aplica web-pin.yaml y web-spread.yaml."
echo "4. Verifica web-pin solo en A (2 Pods) y web-spread 2/2 entre A y B."
echo "5. Mueve tf-lab/pin=target de A a B y drena A usando exclusivamente"
echo "   --pod-selector=lab=taskflow-nodes, sin expulsar cargas ajenas."
echo "6. Verifica web-pin 2/2 en B y que no queden Pods activos del lab en A; luego uncordon A."
echo "7. Compara UID: un drain recrea los Pods controlados; no mueve el mismo Pod entre nodos."
echo "================================================================="
