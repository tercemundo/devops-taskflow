#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-pods"
EXPECTED_WORK_DIR="/tmp/lab-k8s-pods"
NS="taskflow-pods"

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
  name: taskflow-pods
  labels:
    curso: devops-taskflow
---
apiVersion: v1
kind: Pod
metadata:
  name: primer-pod
  namespace: taskflow-pods
  labels:
    app: demo-pod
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

cat << 'EOF' > pod-secundario.yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-diagnostico
  namespace: taskflow-pods
  labels:
    app: diagnostico
    tier: backend
spec:
  containers:
    - name: busybox
      image: busybox:1.36
      imagePullPolicy: IfNotPresent
      command:
        - sh
        - -c
        - 'while true; do echo "sigo vivo $(date +%T)"; sleep 10; done'
      resources:
        requests:
          cpu: "20m"
          memory: "16Mi"
        limits:
          cpu: "50m"
          memory: "32Mi"
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Namespace declarativo, Pod suelto, inspección y mortalidad):"
echo "1. Crea el namespace y el Pod con un solo apply: kubectl apply -f ns-pod.yaml"
echo "2. Espera a que el Pod esté Ready: kubectl -n taskflow-pods wait --for=condition=Ready pod/primer-pod --timeout=90s"
echo "3. Confirma el aislamiento: en dos terminales, listá los pods con -A y sin -A y compará."
echo "4. Inspeccioná el Pod: kubectl -n taskflow-pods get pod primer-pod -o wide"
echo "5. Detallá el spec: kubectl -n taskflow-pods describe pod primer-pod"
echo "6. Levantá el Pod secundario: kubectl apply -f pod-secundario.yaml"
echo "7. Verificá que no se auto-repara: borrá primer-pod (kubectl -n taskflow-pods delete pod primer-pod)"
echo "   y comprobá que NO vuelve a aparecer: kubectl -n taskflow-pods get pod"
echo "8. Compará con un Deployment (solo visualizar, no hace falta crearlo):"
echo "   kubectl create deployment web --image=nginx:1.27-alpine -n taskflow-pods --dry-run=client -o yaml"
echo "================================================================="
