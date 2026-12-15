#!/usr/bin/env bash
# ============================================================================
# GENERADOR — Lab 01: Qué es un Pod, crear uno con nginx, inspeccionarlo, matarlo
# Módulo: 03_kubernetes
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-pod-nginx"
EXPECTED_WORK_DIR="/tmp/lab-k8s-pod-nginx"
NS="taskflow-pod-01"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > ns-pod.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-pod-01
  labels:
    curso: devops-taskflow
---
apiVersion: v1
kind: Pod
metadata:
  name: nginx-pod
  namespace: taskflow-pod-01
  labels:
    app: nginx
    tier: frontend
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
echo "CONSIGNA (Qué es un Pod, nginx, inspección y mortalidad):"
echo "1. Crea el namespace y el Pod: kubectl apply -f ns-pod.yaml"
echo "2. Espera a que el Pod esté Ready: kubectl -n $NS wait --for=condition=Ready pod/nginx-pod --timeout=90s"
echo "3. Inspecciona el Pod: kubectl -n $NS get pod nginx-pod -o wide"
echo "4. Detalla el spec completo: kubectl -n $NS describe pod nginx-pod"
echo "5. Ver los logs: kubectl -n $NS logs nginx-pod"
echo "6. Entra al contenedor: kubectl -n $NS exec -it nginx-pod -- sh"
echo "7. Mata el Pod: kubectl -n $NS delete pod nginx-pod --wait=true"
echo "8. Verifica que NO vuelve (no hay controlador): kubectl -n $NS get pod"
echo "================================================================="