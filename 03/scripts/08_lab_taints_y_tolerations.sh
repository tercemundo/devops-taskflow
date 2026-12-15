#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-taints"
EXPECTED_WORK_DIR="/tmp/lab-k8s-taints"
NS="taskflow-taints"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

# El generador sólo prepara archivos locales; no ejecuta kubectl.
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > deployments.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-sin-toleracion
  namespace: taskflow-taints
  labels:
    app: web-sin-toleracion
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web-sin-toleracion
  template:
    metadata:
      labels:
        app: web-sin-toleracion
    spec:
      nodeSelector:
        tf-lab/taints-target: "true"
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-con-toleracion
  namespace: taskflow-taints
  labels:
    app: web-con-toleracion
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web-con-toleracion
  template:
    metadata:
      labels:
        app: web-con-toleracion
    spec:
      nodeSelector:
        tf-lab/taints-target: "true"
      tolerations:
        - key: tf-lab/dedicated
          operator: Equal
          value: special
          effect: NoSchedule
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (taint NoSchedule y tolerations con scheduling determinista):"
echo "1. Verificá al menos 2 nodos sin la label node-role.kubernetes.io/control-plane."
echo "2. Elegí un agent, marcalo con tf-lab/taints-target=true y creá el namespace $NS."
echo "3. Aplicá deployments.yaml y verificá ambos Pods Running en ese nodo."
echo "4. Aplicá: kubectl taint nodes <agent> tf-lab/dedicated=special:NoSchedule --overwrite"
echo "5. Observá que NoSchedule no expulsa los Pods activos. Borrá ambos Pods para"
echo "   forzar replanning: el intolerante debe quedar Pending y el tolerante Running."
echo "6. Quitá el taint, borrá el Pod Pending y verificá que su reemplazo quede Running."
echo "7. No uses drain. El cleanup quitará únicamente la label y el taint del lab."
echo "================================================================="
