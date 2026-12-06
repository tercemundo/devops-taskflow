#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-probes"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > app-con-sondas.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-probes
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api-health-demo
  namespace: taskflow-probes
spec:
  replicas: 2
  selector:
    matchLabels:
      app: api-health-demo
  template:
    metadata:
      labels:
        app: api-health-demo
    spec:
      containers:
        - name: api
          image: python:3.12-slim
          command: ["python3", "-c"]
          args:
            - |
              import http.server, socketserver, time, os
              START = time.time()
              class Handler(http.server.BaseHTTPRequestHandler):
                  def do_GET(self):
                      # Simula arranque lento de 15 segundos para StartupProbe
                      if self.path == "/health/startup":
                          self.send_response(200 if time.time() - START > 15 else 503)
                      # Si existe /tmp/unhealthy falla Readiness (saca del Service sin reiniciar)
                      elif self.path == "/health/ready":
                          self.send_response(503 if os.path.exists("/tmp/unhealthy") else 200)
                      # Si existe /tmp/deadlock falla Liveness (K8s reinicia el contenedor)
                      elif self.path == "/health/live":
                          self.send_response(500 if os.path.exists("/tmp/deadlock") else 200)
                      else:
                          self.send_response(200)
                      self.end_headers()
                      self.wfile.write(b"OK")
              # El contenedor reiniciado conserva la red del Pod: permite reutilizar
              # el puerto si quedaron conexiones TCP del proceso anterior.
              socketserver.TCPServer.allow_reuse_address = True
              socketserver.TCPServer(("", 8000), Handler).serve_forever()
          ports:
            - containerPort: 8000
          startupProbe:
            httpGet:
              path: /health/startup
              port: 8000
            failureThreshold: 10
            periodSeconds: 3
          readinessProbe:
            httpGet:
              path: /health/ready
              port: 8000
            periodSeconds: 5
          livenessProbe:
            httpGet:
              path: /health/live
              port: 8000
            periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: api-health-svc
  namespace: taskflow-probes
spec:
  selector:
    app: api-health-demo
  ports:
    - port: 80
      targetPort: 8000
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (StartupProbe, ReadinessProbe vs LivenessProbe):"
echo "1. Aplica: kubectl apply -f app-con-sondas.yaml"
echo "2. Observa como los Pods tardan ~15s en pasar a READY 1/1 gracias a startupProbe:"
echo "   kubectl -n taskflow-probes get pods -w"
echo "3. Simula fallo de dependencia en un Pod (Readiness):"
echo "   kubectl -n taskflow-probes exec <pod-1> -- touch /tmp/unhealthy"
echo "   Verifica que READY pasa a 0/1 y su IP desaparece de 'kubectl -n taskflow-probes get endpoints api-health-svc' SIN reiniciar el contenedor."
echo "4. Simula bloqueo interno (Liveness):"
echo "   kubectl -n taskflow-probes exec <pod-2> -- touch /tmp/deadlock"
echo "   Verifica en 'kubectl -n taskflow-probes get pods' como RESTARTS incrementa a 1."
echo "================================================================="
