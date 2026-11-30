#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# Servicio Python que expone métricas Prometheus reales y genera errores controlados
cat << 'EOF' > metrics-generator.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-metrics-app
  namespace: taskflow-obs
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-metrics-app
  template:
    metadata:
      labels:
        app: taskflow-metrics-app
      annotations:
        prometheus.io/scrape: "true"
        prometheus.io/port: "8000"
        prometheus.io/path: "/metrics"
    spec:
      containers:
        - name: app
          image: python:3.12-slim
          command: ["sh", "-c"]
          args:
            - |
              pip install -q prometheus_client && python3 -c '
              import time, random, json
              from http.server import HTTPServer, BaseHTTPRequestHandler
              from prometheus_client import Counter, Histogram, generate_latest, CONTENT_TYPE_LATEST

              REQ_COUNT = Counter("taskflow_http_requests_total", "Total requests", ["method", "status"])
              REQ_LAT = Histogram("taskflow_http_duration_seconds", "Latencia HTTP")

              class Handler(BaseHTTPRequestHandler):
                  def do_GET(self):
                      if self.path == "/metrics":
                          self.send_response(200)
                          self.send_header("Content-Type", CONTENT_TYPE_LATEST)
                          self.end_headers()
                          self.wfile.write(generate_latest())
                          return
                      with REQ_LAT.time():
                          time.sleep(random.uniform(0.05, 0.4))
                          status = "500" if self.path == "/error" or random.random() < 0.15 else "200"
                          REQ_COUNT.labels(method="GET", status=status).inc()
                          print(json.dumps({"level": "ERROR" if status=="500" else "INFO", "path": self.path, "status": status}), flush=True)
                          self.send_response(int(status))
                          self.end_headers()
                          self.wfile.write(b"TaskFlow Observability Test")

              HTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
              '
          ports:
            - containerPort: 8000
---
apiVersion: v1
kind: Service
metadata:
  name: taskflow-metrics-svc
  namespace: taskflow-obs
spec:
  selector:
    app: taskflow-metrics-app
  ports:
    - name: http
      port: 8000
      targetPort: 8000
EOF

cat << 'EOF' > prometheus-rule-taskflow.yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: taskflow-alerts
  namespace: monitoring
  labels:
    release: monitoring
spec:
  groups:
    - name: taskflow.rules
      rules:
        - alert: TaskFlowHighErrorRate
          expr: |
            sum(rate(taskflow_http_requests_total{status="500"}[2m]))
            /
            sum(rate(taskflow_http_requests_total[2m])) > 0.10
          for: 1m
          labels:
            severity: critical
          annotations:
            summary: "Tasa de errores HTTP 500 superior al 10% en TaskFlow"
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Prometheus, PromQL, Logs JSON en Loki y Alertmanager):"
echo "1. Despliega la app instrumentada: kubectl apply -f metrics-generator.yaml"
echo "2. Genera trafico continuo desde otro Pod:"
echo "   kubectl -n taskflow-obs run loadgen --rm -it --image=busybox:1.36 -- sh -c 'while true; do wget -qO- http://taskflow-metrics-svc:8000/tasks; sleep 0.2; done'"
echo "3. En Grafana (port-forward de kube-prometheus-stack), ejecuta en Explore (Prometheus):"
echo "   - Tasa de errores: sum(rate(taskflow_http_requests_total{status="500"}[2m])) / sum(rate(taskflow_http_requests_total[2m]))"
echo "   - Latencia P95: histogram_quantile(0.95, rate(taskflow_http_duration_seconds_bucket[2m]))"
echo "4. En Explore (Loki), filtra los logs JSON estructurados de errores:"
echo "   {namespace="taskflow-obs"} | json | level="ERROR""
echo "5. Aplica prometheus-rule-taskflow.yaml y verifica el disparo en Alertmanager."
echo "================================================================="
