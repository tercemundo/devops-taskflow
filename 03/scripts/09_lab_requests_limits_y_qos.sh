#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-limits"
EXPECTED_WORK_DIR="/tmp/lab-k8s-limits"
NS="taskflow-limits"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > qos-pods.yaml
apiVersion: v1
kind: Pod
metadata:
  name: qos-guaranteed
  namespace: taskflow-limits
  labels:
    app: qos-guaranteed
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
      resources:
        requests:
          cpu: "100m"
          memory: "64Mi"
        limits:
          cpu: "100m"
          memory: "64Mi"
---
apiVersion: v1
kind: Pod
metadata:
  name: qos-burstable
  namespace: taskflow-limits
  labels:
    app: qos-burstable
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
      resources:
        requests:
          cpu: "50m"
          memory: "32Mi"
        limits:
          cpu: "100m"
          memory: "64Mi"
---
apiVersion: v1
kind: Pod
metadata:
  name: qos-besteffort
  namespace: taskflow-limits
  labels:
    app: qos-besteffort
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
EOF

cat << 'EOF' > oom-demo.yaml
apiVersion: v1
kind: Pod
metadata:
  name: oom-demo
  namespace: taskflow-limits
  labels:
    app: oom-demo
spec:
  restartPolicy: Never
  containers:
    - name: memory-consumer
      image: python:3.12-slim
      command: ["python3", "-c"]
      args:
        - |
          blocks = []
          while True:
              # Cada objeto bytes reserva y escribe 4 MiB reales.
              blocks.append(b"x" * (4 * 1024 * 1024))
      resources:
        limits:
          memory: "64Mi"
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (requests, limits, QoS y OOMKilled):"
echo "1. Crea el namespace: kubectl create ns $NS"
echo "2. Aplica qos-pods.yaml y espera listos los tres Pods."
echo "3. Comprueba las clases Guaranteed, Burstable y BestEffort, y sus requests/limits."
echo "4. Aplica oom-demo.yaml y observa su estado hasta OOMKilled."
echo "5. Verifica reason=OOMKilled, exitCode=137 y restartCount=0 (restartPolicy: Never)."
echo "6. Explica por que CPU excedida provoca throttling y memoria excedida provoca OOM."
echo "================================================================="
