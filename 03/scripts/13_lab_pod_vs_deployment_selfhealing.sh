#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-selfhealing"
EXPECTED_WORK_DIR="/tmp/lab-k8s-selfhealing"
NS="taskflow-selfhealing"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > ns.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-selfhealing
  labels:
    curso: devops-taskflow
EOF

cat << 'EOF' > pod-suelto.yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-suelto
  namespace: taskflow-selfhealing
  labels:
    app: pod-suelto
spec:
  containers:
    - name: nginx
      image: nginx:1.27-alpine
      imagePullPolicy: IfNotPresent
      resources:
        requests:
          cpu: "50m"
          memory: "64Mi"
        limits:
          cpu: "100m"
          memory: "128Mi"
EOF

cat << 'EOF' > deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-selfhealing
  namespace: taskflow-selfhealing
  labels:
    app: web-selfhealing
spec:
  replicas: 3
  selector:
    matchLabels:
      app: web-selfhealing
  template:
    metadata:
      labels:
        app: web-selfhealing
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          imagePullPolicy: IfNotPresent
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

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Pod suelto vs Deployment: jerarquía Deploy -> RS -> Pod y auto-reparación):"
echo "1. Crea el namespace: kubectl apply -f ns.yaml"
echo "2. Levantá el Pod suelto y el Deployment al mismo tiempo:"
echo "   kubectl apply -f pod-suelto.yaml -f deployment.yaml"
echo "3. Esperá los 3 réplicas: kubectl -n taskflow-selfhealing rollout status deployment/web-selfhealing --timeout=120s"
echo "4. Mirá la jerarquía completa: kubectl -n taskflow-selfhealing get deploy,rs,pod -o wide"
echo "   (el nombre del ReplicaSet lleva el hash del pod-template del Deployment)."
echo "5. Matar el Pod suelto: kubectl -n taskflow-selfhealing delete pod pod-suelto"
echo "   y comprobá que NO vuelve: kubectl -n taskflow-selfhealing get pod"
echo "6. Matar un Pod del Deployment: borrá uno de sus pods con delete pod <nombre>"
echo "   y mirá cómo el ReplicaSet lo reemplaza al instante:"
echo "   kubectl -n taskflow-selfhealing get pod -w"
echo "7. Verificá el balance: kubectl -n taskflow-selfhealing get pods -o wide"
echo "   (las 3 réplicas siguen, en algún nodo del clúster)."
echo "8. Escalá el Deployment a 5 réplicas y observá cómo crece el ReplicaSet:"
echo "   kubectl -n taskflow-selfhealing scale deployment/web-selfhealing --replicas=5"
echo "   kubectl -n taskflow-selfhealing get deploy,rs,pod"
echo "================================================================="
