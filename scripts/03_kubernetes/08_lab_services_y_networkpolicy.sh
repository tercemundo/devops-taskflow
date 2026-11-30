#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-network"
EXPECTED_WORK_DIR="/tmp/lab-k8s-network"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > web.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: taskflow-net
  labels:
    app: web
spec:
  replicas: 3
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - name: http
              containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: web-svc
  namespace: taskflow-net
spec:
  type: ClusterIP
  selector:
    app: web
  ports:
    - name: http
      protocol: TCP
      port: 80
      targetPort: 80
EOF

cat <<'EOF' > clients.yaml
apiVersion: v1
kind: Pod
metadata:
  name: client-allowed
  namespace: taskflow-net
  labels:
    app: client
    access: allowed
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
---
apiVersion: v1
kind: Pod
metadata:
  name: client-denied
  namespace: taskflow-net
  labels:
    app: client
    access: denied
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
EOF

cat <<'EOF' > networkpolicy-default-deny.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: web-default-deny
  namespace: taskflow-net
spec:
  podSelector:
    matchLabels:
      app: web
  policyTypes:
    - Ingress
  # Sin reglas ingress: deniega todo el ingreso a los Pods seleccionados.
EOF

cat <<'EOF' > networkpolicy-allow-allowed.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: web-allow-allowed
  namespace: taskflow-net
spec:
  podSelector:
    matchLabels:
      app: web
  policyTypes:
    - Ingress
  ingress:
    - from:
        # Sin namespaceSelector: sólo Pods de este mismo namespace.
        - podSelector:
            matchLabels:
              access: allowed
      ports:
        - protocol: TCP
          port: 80
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Service ClusterIP y NetworkPolicy ingress):"
echo "1. Crea el namespace taskflow-net y aplica web.yaml y clients.yaml."
echo "2. Espera las 3 réplicas y verifica que web-svc tenga 3 endpoints."
echo "3. Antes de aplicar políticas, prueba HTTP desde client-allowed y client-denied:"
echo "   kubectl -n taskflow-net exec <cliente> -- wget -q -O /dev/null -T 3 http://web-svc/"
echo "4. Aplica networkpolicy-default-deny.yaml y comprueba con polling que ambos clientes fallan."
echo "5. Aplica networkpolicy-allow-allowed.yaml: allowed debe responder y denied debe seguir fallando."
echo "6. Usa timeouts y reintentos; no evalues una política con un único intento inmediato."
echo "================================================================="
