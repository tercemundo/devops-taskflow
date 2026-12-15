#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-hpa"
EXPECTED_WORK_DIR="/tmp/lab-k8s-hpa"
NS="taskflow-hpa"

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
  name: taskflow-hpa
  labels:
    curso: devops-taskflow
EOF

cat << 'EOF' > deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hpa-web
  namespace: taskflow-hpa
  labels:
    app: hpa-web
spec:
  replicas: 1
  selector:
    matchLabels:
      app: hpa-web
  template:
    metadata:
      labels:
        app: hpa-web
    spec:
      containers:
        - name: php-apache
          image: registry.k8s.io/hpa-example
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 80
          resources:
            requests:
              cpu: "100m"
              memory: "64Mi"
            limits:
              cpu: "500m"
              memory: "128Mi"
EOF

cat << 'EOF' > service.yaml
apiVersion: v1
kind: Service
metadata:
  name: hpa-web-svc
  namespace: taskflow-hpa
  labels:
    app: hpa-web
spec:
  type: ClusterIP
  selector:
    app: hpa-web
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF

cat << 'EOF' > hpa.yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: hpa-web
  namespace: taskflow-hpa
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: hpa-web
  minReplicas: 1
  maxReplicas: 5
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 50
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (HPA v2 con carga simulada y metrics-server):"
echo "1. Verificá las métricas del clúster: kubectl top nodes"
echo "   (si falla, metrics-server no está instalado: instalalo antes de continuar)."
echo "2. Crea namespace, Deployment y Service: kubectl apply -f ns.yaml -f deployment.yaml -f service.yaml"
echo "3. Esperá el primer Pod: kubectl -n taskflow-hpa rollout status deployment/hpa-web --timeout=180s"
echo "4. Aplicá el HPA: kubectl apply -f hpa.yaml"
echo "5. Mirá el estado inicial (CURRENT CPU desconocido los primeros 15-30s):"
echo "   kubectl -n taskflow-hpa get hpa"
echo "   kubectl -n taskflow-hpa describe hpa hpa-web"
echo "6. Generá carga desde un Pod cliente (10 requests concurrentes durante 60s):"
echo "   kubectl -n taskflow-hpa run carga --rm -it --restart=Never --image=busybox:1.36 --"
echo "   sh -c 'while true; do wget -q -O- http://hpa-web-svc; done'"
echo "   (dejá corriendo unos 60 segundos y cancelá con Ctrl+C)."
echo "7. Mirá cómo escala: kubectl -n taskflow-hpa get hpa -w  y  kubectl -n taskflow-hpa get pod -w"
echo "8. Cuando dejes la carga, esperá el período de cooldown y verificá el scale-down:"
echo "   kubectl -n taskflow-hpa get hpa"
echo "================================================================="
