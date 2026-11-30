#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

# El generador sólo escribe en WORK_DIR: no aplica recursos ni instala paquetes.
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > app.py
#!/usr/bin/env python3
"""Counter e Histogram Prometheus con stdlib; /tasks=200 y /error=500."""
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BUCKETS = (0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5)
COUNTS = {200: 0, 500: 0}
HISTOGRAM = [0 for _ in BUCKETS]
HISTOGRAM_SUM = 0.0
LOCK = threading.Lock()


def observe(status, duration):
    global HISTOGRAM_SUM
    with LOCK:
        COUNTS[status] += 1
        HISTOGRAM_SUM += duration
        # Los buckets de Prometheus son acumulativos.
        for index, upper_bound in enumerate(BUCKETS):
            if duration <= upper_bound:
                HISTOGRAM[index] += 1


def render_metrics():
    with LOCK:
        counts = dict(COUNTS)
        buckets = list(HISTOGRAM)
        histogram_sum = HISTOGRAM_SUM

    lines = [
        "# HELP taskflow_http_requests_total Requests HTTP de TaskFlow",
        "# TYPE taskflow_http_requests_total counter",
    ]
    for status in (200, 500):
        lines.append(
            'taskflow_http_requests_total{method="GET",status="%s"} %s'
            % (status, counts[status])
        )
    lines.extend([
        "# HELP taskflow_http_duration_seconds Latencia de requests HTTP",
        "# TYPE taskflow_http_duration_seconds histogram",
    ])
    total = sum(counts.values())
    for index, upper_bound in enumerate(BUCKETS):
        label = ("%s" % upper_bound).rstrip("0").rstrip(".")
        lines.append(
            'taskflow_http_duration_seconds_bucket{le="%s"} %s'
            % (label, buckets[index])
        )
    lines.extend([
        'taskflow_http_duration_seconds_bucket{le="+Inf"} %s' % total,
        "taskflow_http_duration_seconds_sum %.9f" % histogram_sum,
        "taskflow_http_duration_seconds_count %s" % total,
    ])
    return ("\n".join(lines) + "\n").encode("utf-8")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, _format, *_args):
        # La aplicación sólo emite sus eventos JSON por stdout.
        return

    def respond(self, status, body, content_type="text/plain; charset=utf-8"):
        payload = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/healthz":
            self.respond(200, "ok\n")
            return
        if path == "/metrics":
            self.respond(
                200,
                render_metrics(),
                "text/plain; version=0.0.4; charset=utf-8",
            )
            return
        if path not in ("/tasks", "/ok", "/error"):
            self.respond(404, "usar /tasks, /ok, /error o /metrics\n")
            return

        started = time.monotonic()
        if path == "/error":
            time.sleep(0.20)
            status = 500
            level = "ERROR"
        else:
            time.sleep(0.05)
            status = 200
            level = "INFO"
        duration = time.monotonic() - started
        observe(status, duration)
        print(json.dumps({
            "level": level,
            "path": path,
            "status": status,
            "duration_seconds": round(duration, 6),
        }, separators=(",", ":")), flush=True)
        self.respond(status, "TaskFlow observabilidad\n")


class Server(ThreadingHTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    Server(("0.0.0.0", 8000), Handler).serve_forever()
EOF

cat <<'EOF' > metrics-generator.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs
  labels:
    taskflow.io/lab: observabilidad-01
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: taskflow-metrics-code
  namespace: taskflow-obs
  labels:
    app: taskflow-metrics-app
    taskflow.io/lab: observabilidad-01
data:
  app.py: |
EOF
sed 's/^/    /' app.py >> metrics-generator.yaml
cat <<'EOF' >> metrics-generator.yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-metrics-app
  namespace: taskflow-obs
  labels:
    app: taskflow-metrics-app
    taskflow.io/lab: observabilidad-01
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-metrics-app
  template:
    metadata:
      labels:
        app: taskflow-metrics-app
        taskflow.io/lab: observabilidad-01
      annotations:
        # Son pistas para otros mecanismos; NO reemplazan al ServiceMonitor.
        prometheus.io/scrape: "true"
        prometheus.io/port: "8000"
        prometheus.io/path: "/metrics"
    spec:
      containers:
        - name: app
          image: python:3.12-alpine
          command: ["python3", "/opt/taskflow/app.py"]
          ports:
            - name: http
              containerPort: 8000
          readinessProbe:
            httpGet:
              path: /healthz
              port: http
            initialDelaySeconds: 1
            periodSeconds: 5
          livenessProbe:
            httpGet:
              path: /healthz
              port: http
            periodSeconds: 10
          resources:
            requests:
              cpu: 50m
              memory: 64Mi
            limits:
              cpu: 250m
              memory: 128Mi
          volumeMounts:
            - name: code
              mountPath: /opt/taskflow
              readOnly: true
      volumes:
        - name: code
          configMap:
            name: taskflow-metrics-code
---
apiVersion: v1
kind: Service
metadata:
  name: taskflow-metrics-svc
  namespace: taskflow-obs
  labels:
    app: taskflow-metrics-app
    scrape: enabled
    taskflow.io/lab: observabilidad-01
spec:
  selector:
    app: taskflow-metrics-app
  ports:
    - name: http
      protocol: TCP
      port: 8000
      targetPort: http
EOF

cat <<'EOF' > servicemonitor-taskflow.yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: taskflow-obs-servicemonitor
  namespace: monitoring
  labels:
    release: monitoring
    taskflow.io/lab: observabilidad-01
spec:
  # El ServiceMonitor vive con Prometheus, pero selecciona Services del lab.
  namespaceSelector:
    matchNames:
      - taskflow-obs
  selector:
    matchLabels:
      app: taskflow-metrics-app
      scrape: enabled
  endpoints:
    - port: http
      path: /metrics
      interval: 15s
      scrapeTimeout: 10s
EOF

cat <<'EOF' > load-generator.yaml
apiVersion: v1
kind: Pod
metadata:
  name: taskflow-loadgen
  namespace: taskflow-obs
  labels:
    app: taskflow-loadgen
    taskflow.io/lab: observabilidad-01
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["/bin/sh", "-c"]
      args:
        - |
          # 3 éxitos + 1 error: 25 % determinista, aproximadamente 4 RPS.
          while true; do
            i=1
            while [ "$i" -le 3 ]; do
              wget -q -O /dev/null -T 5 http://taskflow-metrics-svc:8000/tasks || true
              sleep 0.25
              i=$((i + 1))
            done
            wget -q -O /dev/null -T 5 http://taskflow-metrics-svc:8000/error || true
            sleep 0.25
          done
      resources:
        requests:
          cpu: 20m
          memory: 16Mi
        limits:
          cpu: 100m
          memory: 32Mi
EOF

cat <<'EOF' > prometheus-rule-taskflow.yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: taskflow-alerts
  namespace: monitoring
  labels:
    release: monitoring
    taskflow.io/lab: observabilidad-01
spec:
  groups:
    - name: taskflow.rules
      rules:
        - alert: TaskFlowHighErrorRate
          expr: |
            sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc",status="500"}[1m]))
            /
            clamp_min(sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc"}[1m])), 0.000001)
            > 0.10
          for: 30s
          labels:
            severity: critical
            lab: taskflow-obs
          annotations:
            summary: "TaskFlow supera 10 % de respuestas HTTP 500"
            description: "La proporción de errores se mantiene por encima del umbral durante 30 segundos."
EOF

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
El generador sólo creó archivos locales; no aplicó nada en el clúster.

CONSIGNA (Counter/Histogram, ServiceMonitor, Loki y alerta):
1. Aplicá metrics-generator.yaml y esperá el rollout de taskflow-metrics-app.
2. Aplicá servicemonitor-taskflow.yaml. Las anotaciones del Pod, por sí solas,
   no descubren el target en este Prometheus.
3. Aplicá prometheus-rule-taskflow.yaml y load-generator.yaml. El tráfico tiene
   25 % de errores deterministas (no hay azar ni porcentajes probabilísticos).
4. Con polling, verificá target UP, error rate > 0.10 y P95 con sum by (le).
5. Buscá en Loki: {namespace="taskflow-obs"} | json | level="ERROR".
6. Verificá TaskFlowHighErrorRate firing en Prometheus y recibida en Alertmanager.
7. Borrá taskflow-loadgen al terminar; el cleanup conserva el stack compartido.

La respuesta ejecutable realiza todos los pasos y verificaciones con timeouts.
=================================================================
EOF
