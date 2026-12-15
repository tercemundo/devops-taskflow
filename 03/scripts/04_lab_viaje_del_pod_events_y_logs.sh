#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-viaje"
EXPECTED_WORK_DIR="/tmp/lab-k8s-viaje"
NS="taskflow-viaje"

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
  name: taskflow-viaje
  labels:
    curso: devops-taskflow
---
apiVersion: v1
kind: Pod
metadata:
  name: viaje-web
  namespace: taskflow-viaje
  labels:
    app: viaje-web
spec:
  containers:
    - name: nginx
      image: nginx:1.27-alpine
      imagePullPolicy: Always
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

cat << 'EOF' > pod-imagen-rota.yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-imagen-rota
  namespace: taskflow-viaje
  labels:
    caso: imagen-rota
spec:
  containers:
    - name: web
      image: nginx:9.9.9-no-existe
      imagePullPolicy: IfNotPresent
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
echo "CONSIGNA (El viaje del Pod: Scheduled, Pulling, Pulled y troubleshooting de imágenes):"
echo "1. Crea el namespace y el Pod: kubectl apply -f ns-pod.yaml"
echo "2. Seguí el viaje en vivo desde otra terminal: kubectl -n taskflow-viaje get pod viaje-web -w"
echo "3. Mirá el detalle del spec y el status: kubectl -n taskflow-viaje describe pod viaje-web"
echo "4. Revisá los eventos que cuentan la historia completa (Scheduled -> Pulling -> Pulled"
echo "   -> Created -> Started): kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp"
echo "5. Probá el troubleshooting: aplicá pod-imagen-rota.yaml y mirá su describe y sus eventos"
echo "   (ImagePullBackOff / ErrImagePull): kubectl apply -f pod-imagen-rota.yaml"
echo "   kubectl -n taskflow-viaje describe pod pod-imagen-rota | tail -12"
echo "6. Corregí el nombre de imagen inexistente con kubectl set image sobre el Pod"
echo "   (o editándolo) hasta que arranque: kubectl -n taskflow-viaje set image pod/pod-imagen-rota web=nginx:1.27-alpine"
echo "   (nota: el campo image SÍ es actualizable en un Pod existente)."
echo "7. Volvé a mirar los eventos: kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp"
echo "   y confirmá que el Pod quedó Running: kubectl -n taskflow-viaje get pod"
echo "================================================================="
