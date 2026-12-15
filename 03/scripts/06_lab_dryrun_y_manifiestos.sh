#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-dryrun"
EXPECTED_WORK_DIR="/tmp/lab-k8s-dryrun"
NS="taskflow-dryrun"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

# El generador sólo prepara archivos locales; no ejecuta kubectl.
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-web
  namespace: taskflow-dryrun
  labels:
    app: taskflow-web
spec:
  replicas: 2
  selector:
    matchLabels:
      app: taskflow-web
  template:
    metadata:
      labels:
        app: taskflow-web
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

cat <<'EOF' > service.yaml
apiVersion: v1
kind: Service
metadata:
  name: taskflow-web-svc
  namespace: taskflow-dryrun
spec:
  type: ClusterIP
  selector:
    app: taskflow-web
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (dry-run, validación, manifiestos y kubectl diff):"
echo "1. Creá el namespace: kubectl create ns $NS"
echo "2. Probá kubectl create con --dry-run=client y --dry-run=server para"
echo "   el Deployment y el Service. Comprobá que ninguno de los dos objetos persista."
echo "3. Ejecutá kubectl apply con ambos dry-run sobre deployment.yaml y service.yaml."
echo "   Compará la salida client/server y observá defaulting y validación del apiserver."
echo "4. Aplicá realmente ambos manifiestos, esperá el rollout y verificá 2 endpoints."
echo "5. Ejecutá kubectl diff sin cambios (exit 0) y con una copia temporal del"
echo "   Deployment a 3 réplicas (exit 1). Un código >1 indica error, no diferencias."
echo "6. Restaurá/verificá el estado final de 2 réplicas sin modificar el YAML fuente."
echo "================================================================="
