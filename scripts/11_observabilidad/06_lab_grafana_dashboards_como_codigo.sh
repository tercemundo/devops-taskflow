#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad-grafana"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-grafana"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > app.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs-dashboards
  labels:
    app.kubernetes.io/part-of: taskflow-obs06
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-obs06-app
  namespace: taskflow-obs-dashboards
  labels:
    app: taskflow-obs06-app
    app.kubernetes.io/part-of: taskflow-obs06
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-obs06-app
  template:
    metadata:
      labels:
        app: taskflow-obs06-app
        app.kubernetes.io/part-of: taskflow-obs06
    spec:
      containers:
        - name: app
          image: python:3.12-alpine
          command: ["python3", "-u", "-c"]
          args:
            - |
              import json
              import threading
              import time
              import urllib.error
              import urllib.request
              from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

              lock = threading.Lock()
              secuencia = 0
              contadores = {"200": 0, "500": 0}

              class Handler(BaseHTTPRequestHandler):
                  def do_GET(self):
                      global secuencia
                      if self.path == "/health":
                          self.responder(200, b'{"status":"ok"}', "application/json")
                          return
                      if self.path == "/metrics":
                          with lock:
                              valores = dict(contadores)
                          lineas = [
                              "# HELP taskflow_obs06_http_requests_total Requests sintéticos de TaskFlow.",
                              "# TYPE taskflow_obs06_http_requests_total counter",
                          ]
                          for status in sorted(valores):
                              lineas.append(
                                  'taskflow_obs06_http_requests_total{path="/tasks",status="%s"} %d'
                                  % (status, valores[status])
                              )
                          lineas.extend([
                              "# HELP taskflow_obs06_up La aplicación está respondiendo.",
                              "# TYPE taskflow_obs06_up gauge",
                              "taskflow_obs06_up 1",
                              "",
                          ])
                          self.responder(200, "\n".join(lineas).encode(), "text/plain; version=0.0.4; charset=utf-8")
                          return
                      if self.path == "/tasks":
                          with lock:
                              secuencia += 1
                              status = "500" if secuencia % 5 == 0 else "200"
                              contadores[status] += 1
                          self.responder(int(status), b"TaskFlow observabilidad 06\n")
                          return
                      self.responder(404, b"not found\n")

                  def responder(self, status, cuerpo, content_type="text/plain; charset=utf-8"):
                      self.send_response(status)
                      self.send_header("Content-Type", content_type)
                      self.send_header("Content-Length", str(len(cuerpo)))
                      self.end_headers()
                      self.wfile.write(cuerpo)

                  def log_message(self, formato, *args):
                      return

              def generar_carga():
                  time.sleep(2)
                  while True:
                      try:
                          with urllib.request.urlopen("http://127.0.0.1:8000/tasks", timeout=2) as respuesta:
                              respuesta.read()
                      except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError):
                          # Los HTTP 500 esperados también llegan como HTTPError.
                          pass
                      time.sleep(1)

              threading.Thread(target=generar_carga, daemon=True).start()
              ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
          ports:
            - name: http
              containerPort: 8000
          readinessProbe:
            httpGet:
              path: /health
              port: http
            initialDelaySeconds: 2
            periodSeconds: 5
          livenessProbe:
            httpGet:
              path: /health
              port: http
            initialDelaySeconds: 5
            periodSeconds: 10
          resources:
            requests:
              cpu: 30m
              memory: 40Mi
            limits:
              cpu: 120m
              memory: 128Mi
---
apiVersion: v1
kind: Service
metadata:
  name: taskflow-obs06-app
  namespace: taskflow-obs-dashboards
  labels:
    app: taskflow-obs06-app
    app.kubernetes.io/part-of: taskflow-obs06
spec:
  selector:
    app: taskflow-obs06-app
  ports:
    - name: http
      protocol: TCP
      port: 8000
      targetPort: http
---
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: taskflow-obs06-app
  namespace: taskflow-obs-dashboards
  labels:
    release: monitoring
    app.kubernetes.io/part-of: taskflow-obs06
spec:
  selector:
    matchLabels:
      app: taskflow-obs06-app
  namespaceSelector:
    matchNames:
      - taskflow-obs-dashboards
  endpoints:
    - port: http
      path: /metrics
      interval: 10s
      scrapeTimeout: 5s
EOF

cat <<'EOF' > dashboard.json
{
  "annotations": {
    "list": []
  },
  "description": "Dashboard como código del laboratorio Observabilidad 06.",
  "editable": false,
  "graphTooltip": 0,
  "id": null,
  "links": [],
  "panels": [
    {
      "datasource": {
        "type": "prometheus",
        "uid": "__PROMETHEUS_UID__"
      },
      "fieldConfig": {
        "defaults": {
          "unit": "reqps",
          "min": 0
        },
        "overrides": []
      },
      "gridPos": {
        "h": 9,
        "w": 12,
        "x": 0,
        "y": 0
      },
      "id": 1,
      "options": {
        "legend": {
          "displayMode": "list",
          "placement": "bottom",
          "showLegend": true
        },
        "tooltip": {
          "mode": "single",
          "sort": "none"
        }
      },
      "targets": [
        {
          "datasource": {
            "type": "prometheus",
            "uid": "__PROMETHEUS_UID__"
          },
          "editorMode": "code",
          "expr": "sum(rate(taskflow_obs06_http_requests_total[1m]))",
          "legendFormat": "RPS total",
          "range": true,
          "refId": "A"
        }
      ],
      "title": "TaskFlow Obs06 - RPS",
      "type": "timeseries"
    },
    {
      "datasource": {
        "type": "prometheus",
        "uid": "__PROMETHEUS_UID__"
      },
      "fieldConfig": {
        "defaults": {
          "unit": "percent",
          "min": 0,
          "max": 100
        },
        "overrides": []
      },
      "gridPos": {
        "h": 9,
        "w": 12,
        "x": 12,
        "y": 0
      },
      "id": 2,
      "options": {
        "legend": {
          "displayMode": "list",
          "placement": "bottom",
          "showLegend": true
        },
        "tooltip": {
          "mode": "single",
          "sort": "none"
        }
      },
      "targets": [
        {
          "datasource": {
            "type": "prometheus",
            "uid": "__PROMETHEUS_UID__"
          },
          "editorMode": "code",
          "expr": "100 * sum(rate(taskflow_obs06_http_requests_total{status=~\"5..\"}[1m])) / sum(rate(taskflow_obs06_http_requests_total[1m]))",
          "legendFormat": "Errores 5xx",
          "range": true,
          "refId": "A"
        }
      ],
      "title": "TaskFlow Obs06 - Errores HTTP 5xx (%)",
      "type": "timeseries"
    }
  ],
  "refresh": "10s",
  "schemaVersion": 30,
  "style": "dark",
  "tags": [
    "taskflow",
    "observabilidad-06",
    "dashboard-as-code"
  ],
  "templating": {
    "list": []
  },
  "time": {
    "from": "now-15m",
    "to": "now"
  },
  "timepicker": {},
  "timezone": "browser",
  "title": "TaskFlow Obs06 - RPS y errores HTTP",
  "uid": "taskflow-obs06",
  "version": 1,
  "weekStart": ""
}
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Grafana dashboards como código):"
echo "1. Aplica app.yaml: expone métricas reales y crea su ServiceMonitor."
echo "2. Descubre por /api/datasources el UID Prometheus actual y reemplaza"
echo "   __PROMETHEUS_UID__ en dashboard.json; conserves el UID taskflow-obs06."
echo "3. Crea el ConfigMap taskflow-obs06-dashboard en taskflow-obs-dashboards"
echo "   con label grafana_dashboard=1 y la clave taskflow-obs06.json."
echo "4. Con un helper propio y auth en variables, haz polling de /api/health y"
echo "   /api/dashboards/uid/taskflow-obs06. Nunca imprimas admin-user/password."
echo "5. Verifica UID, título, 2 paneles, datasource UID y datos numéricos de ambos PromQL."
echo "6. Al borrar SOLO ese ConfigMap, el sidecar debe desaprovisionar ese dashboard."
echo "Stack: Grafana svc monitoring-grafana.monitoring:80; Prometheus svc"
echo "monitoring-kube-prometheus-prometheus.monitoring:9090."
echo "================================================================="
