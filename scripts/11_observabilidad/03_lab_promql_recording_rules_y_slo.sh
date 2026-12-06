#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad-slo"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-slo"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# La aplicación usa únicamente la biblioteca estándar de Python. Los requests
# /tasks y /error alimentan un counter propio; /metrics no se cuenta como tráfico.
cat <<'EOF' > slo-app.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs-slo
  labels:
    app.kubernetes.io/part-of: taskflow-observabilidad-03
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-slo-app
  namespace: taskflow-obs-slo
  labels:
    app: taskflow-slo-app
    app.kubernetes.io/part-of: taskflow-observabilidad-03
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-slo-app
  template:
    metadata:
      labels:
        app: taskflow-slo-app
        app.kubernetes.io/part-of: taskflow-observabilidad-03
    spec:
      containers:
        - name: app
          image: python:3.12-alpine
          command: ["python3", "-c"]
          args:
            - |
              from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
              from threading import Lock
              from urllib.parse import urlsplit

              counts = {"200": 0, "500": 0}
              counts_lock = Lock()

              class Handler(BaseHTTPRequestHandler):
                  def log_message(self, fmt, *args):
                      return

                  def do_GET(self):
                      path = urlsplit(self.path).path
                      if path == "/metrics":
                          with counts_lock:
                              values = dict(counts)
                          lines = [
                              "# HELP taskflow_slo_http_requests_total Requests de prueba del SLO",
                              "# TYPE taskflow_slo_http_requests_total counter",
                          ]
                          for status in ("200", "500"):
                              lines.append(
                                  'taskflow_slo_http_requests_total{method="GET",status="%s",taskflow_lab="observabilidad-03"} %d'
                                  % (status, values[status])
                              )
                          body = ("\n".join(lines) + "\n").encode()
                          self.send_response(200)
                          self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
                          self.send_header("Content-Length", str(len(body)))
                          self.end_headers()
                          self.wfile.write(body)
                          return
                      if path == "/healthz":
                          body = b"ok\n"
                          self.send_response(200)
                          self.send_header("Content-Length", str(len(body)))
                          self.end_headers()
                          self.wfile.write(body)
                          return
                      if path not in ("/tasks", "/error"):
                          self.send_response(404)
                          self.end_headers()
                          return
                      status = "500" if path == "/error" else "200"
                      with counts_lock:
                          counts[status] += 1
                      body = ("TaskFlow SLO demo: %s\n" % status).encode()
                      self.send_response(int(status))
                      self.send_header("Content-Type", "text/plain; charset=utf-8")
                      self.send_header("Content-Length", str(len(body)))
                      self.end_headers()
                      self.wfile.write(body)

              ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
          ports:
            - name: http
              containerPort: 8000
          readinessProbe:
            httpGet:
              path: /healthz
              port: http
            periodSeconds: 5
            timeoutSeconds: 3
          livenessProbe:
            httpGet:
              path: /healthz
              port: http
            periodSeconds: 10
            timeoutSeconds: 3
          resources:
            requests:
              cpu: 20m
              memory: 32Mi
            limits:
              cpu: 200m
              memory: 128Mi
---
apiVersion: v1
kind: Service
metadata:
  name: taskflow-slo-svc
  namespace: taskflow-obs-slo
  labels:
    app: taskflow-slo-app
    app.kubernetes.io/part-of: taskflow-observabilidad-03
spec:
  type: ClusterIP
  selector:
    app: taskflow-slo-app
  ports:
    - name: http
      protocol: TCP
      port: 8000
      targetPort: http
EOF

cat <<'EOF' > slo-load-generator.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-slo-load
  namespace: taskflow-obs-slo
  labels:
    app: taskflow-slo-load
    app.kubernetes.io/part-of: taskflow-observabilidad-03
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-slo-load
  template:
    metadata:
      labels:
        app: taskflow-slo-load
        app.kubernetes.io/part-of: taskflow-observabilidad-03
    spec:
      containers:
        - name: load
          image: busybox:1.36
          command: ["sh", "-c"]
          args:
            - |
              # Nueve 200 por cada 500: proporción de error esperada ~= 0,10.
              while true; do
                for request in 1 2 3 4 5 6 7 8 9; do
                  wget -q -O /dev/null -T 3 http://taskflow-slo-svc:8000/tasks || true
                  sleep 0.2
                done
                wget -q -O /dev/null -T 3 http://taskflow-slo-svc:8000/error || true
                sleep 0.2
              done
          resources:
            requests:
              cpu: 10m
              memory: 16Mi
            limits:
              cpu: 100m
              memory: 64Mi
EOF

# Se instala en monitoring para que el Prometheus del stack lo seleccione con
# release=monitoring; namespaceSelector limita el descubrimiento al Service del lab.
cat <<'EOF' > servicemonitor.yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: taskflow-slo-app
  namespace: monitoring
  labels:
    release: monitoring
    app.kubernetes.io/part-of: taskflow-observabilidad-03
spec:
  namespaceSelector:
    matchNames:
      - taskflow-obs-slo
  selector:
    matchLabels:
      app: taskflow-slo-app
  endpoints:
    - port: http
      path: /metrics
      interval: 15s
      scrapeTimeout: 10s
EOF

cat <<'EOF' > prometheus-rule.yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: taskflow-slo-rules
  namespace: monitoring
  labels:
    release: monitoring
    app.kubernetes.io/part-of: taskflow-observabilidad-03
spec:
  groups:
    - name: taskflow-slo.rules
      interval: 15s
      rules:
        - record: taskflow_slo_requests_per_second
          expr: sum(rate(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03"}[2m]))
        - record: taskflow_slo_errors_per_second
          expr: sum(rate(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03",status="500"}[2m]))
        - record: taskflow_slo_error_ratio
          expr: taskflow_slo_errors_per_second / taskflow_slo_requests_per_second
        - record: taskflow_slo_objective
          expr: vector(0.90)
        - record: taskflow_slo_error_budget
          expr: 1 - taskflow_slo_objective
        - record: taskflow_slo_error_budget_consumed
          expr: taskflow_slo_error_ratio / taskflow_slo_error_budget
        - record: taskflow_slo_error_budget_remaining
          expr: 1 - taskflow_slo_error_budget_consumed
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (PromQL, recording rules y SLO):"
echo "1. Aplica slo-app.yaml y slo-load-generator.yaml; espera los Pods Ready."
echo "2. Aplica servicemonitor.yaml y comprueba que Prometheus scrapea el counter taskflow_slo_*."
echo "3. Aplica prometheus-rule.yaml y espera las reglas taskflow-slo.rules en /api/v1/rules."
echo "4. Consulta RPS, error ratio, objetivo y error budget consumido/restante con la API de Prometheus."
echo "5. Explica rate/increase, la ventana [2m] y la relación SLO=0.90 / presupuesto=0.10."
echo "6. Usa el answers.sh para generar datos y verificar los cálculos; no uses port-forward persistente."
echo "================================================================="
