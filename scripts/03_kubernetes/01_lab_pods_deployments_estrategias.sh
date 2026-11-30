#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-workloads"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > deployment-v1.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-web
  namespace: taskflow-lab
  labels:
    app: taskflow-web
spec:
  replicas: 3
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  selector:
    matchLabels:
      app: taskflow-web
  template:
    metadata:
      labels:
        app: taskflow-web
        version: v1
    spec:
      containers:
        - name: nginx
          image: nginx:1.25-alpine
          ports:
            - containerPort: 80
          resources:
            requests:
              cpu: "50m"
              memory: "64Mi"
            limits:
              cpu: "100m"
              memory: "128Mi"
EOF

cat << 'EOF' > deployment-canary.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-web-canary
  namespace: taskflow-lab
  labels:
    app: taskflow-web
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-web
      track: canary
  template:
    metadata:
      labels:
        app: taskflow-web
        track: canary
        version: v2
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Pods, Deployments, RollingUpdate, Rollback y Canary):"
echo "1. Crea el namespace: kubectl create ns taskflow-lab"
echo "2. Aplica deployment-v1.yaml y observa los Pods: kubectl -n taskflow-lab get pods -o wide"
echo "3. Inspecciona eventos y detalles de un Pod: kubectl -n taskflow-lab describe pod <nombre>"
echo "4. Ejecuta un Rolling Update a nginx:1.27-alpine:"
echo "   kubectl -n taskflow-lab set image deployment/taskflow-web nginx=nginx:1.27-alpine"
echo "   kubectl -n taskflow-lab rollout status deployment/taskflow-web"
echo "5. Simula un despliegue roto (nginx:tag-inexistente), verifica el fallo y haz rollback:"
echo "   kubectl -n taskflow-lab rollout undo deployment/taskflow-web"
echo "6. Despliega deployment-canary.yaml y crea un Service ClusterIP con selector 'app: taskflow-web'"
echo "   para balancear 75% trafico a v1 (3 replicas) y 25% a v2 canary (1 replica)."
echo "================================================================="
