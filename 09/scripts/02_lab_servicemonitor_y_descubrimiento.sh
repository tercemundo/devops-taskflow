#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad-scrape"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-scrape"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

# Sólo se generan manifiestos locales: no se ejecuta kubectl ni se instala nada.
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > app.py
#!/usr/bin/env python3
"""Counter Prometheus implementado sólo con la biblioteca estándar."""
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REQUESTS = 0
LOCK = threading.Lock()


def increment():
    global REQUESTS
    with LOCK:
        REQUESTS += 1


def render_metrics():
    with LOCK:
        requests = REQUESTS
    return (
        "# HELP taskflow_scrape_requests_total Requests /tasks recibidas\n"
        "# TYPE taskflow_scrape_requests_total counter\n"
        'taskflow_scrape_requests_total{method="GET",path="/tasks",status="200"} %s\n'
        % requests
    ).encode("utf-8")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, _format, *_args):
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
        elif path == "/metrics":
            self.respond(
                200,
                render_metrics(),
                "text/plain; version=0.0.4; charset=utf-8",
            )
        elif path == "/tasks":
            increment()
            self.respond(200, "request registrada\n")
        else:
            self.respond(404, "usar /tasks, /healthz o /metrics\n")


class Server(ThreadingHTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    Server(("0.0.0.0", 8000), Handler).serve_forever()
EOF

cat <<'EOF' > app.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs-scrape
  labels:
    taskflow.io/lab: observabilidad-02
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: taskflow-scrape-code
  namespace: taskflow-obs-scrape
  labels:
    app: taskflow-scrape-app
    taskflow.io/lab: observabilidad-02
data:
  app.py: |
EOF
sed 's/^/    /' app.py >> app.yaml
cat <<'EOF' >> app.yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-scrape-app
  namespace: taskflow-obs-scrape
  labels:
    app: taskflow-scrape-app
    taskflow.io/lab: observabilidad-02
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-scrape-app
  template:
    metadata:
      labels:
        app: taskflow-scrape-app
        taskflow.io/lab: observabilidad-02
      annotations:
        # Baseline: estas anotaciones NO crean un target en este ejercicio.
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
          resources:
            requests:
              cpu: 50m
              memory: 48Mi
            limits:
              cpu: 200m
              memory: 96Mi
          volumeMounts:
            - name: code
              mountPath: /opt/taskflow
              readOnly: true
      volumes:
        - name: code
          configMap:
            name: taskflow-scrape-code
---
apiVersion: v1
kind: Service
metadata:
  name: taskflow-scrape-svc
  namespace: taskflow-obs-scrape
  labels:
    # El ServiceMonitor selecciona Services por estas labels, no Pods directamente.
    app: taskflow-scrape-app
    scrape: enabled
    taskflow.io/lab: observabilidad-02
spec:
  selector:
    # Este selector distinto decide qué Pods forman los endpoints del Service.
    app: taskflow-scrape-app
  ports:
    - name: http
      protocol: TCP
      port: 8000
      targetPort: http
EOF

cat <<'EOF' > servicemonitor-scrape.yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: taskflow-scrape-discovery
  namespace: monitoring
  labels:
    # El selector de Prometheus debe aceptar esta label para cargar el objeto.
    release: monitoring
    taskflow.io/lab: observabilidad-02
spec:
  # Sin namespaceSelector, un ServiceMonitor miraría sólo su propio namespace.
  namespaceSelector:
    matchNames:
      - taskflow-obs-scrape
  selector:
    matchLabels:
      app: taskflow-scrape-app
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
  name: taskflow-scrape-loadgen
  namespace: taskflow-obs-scrape
  labels:
    app: taskflow-scrape-loadgen
    taskflow.io/lab: observabilidad-02
spec:
  restartPolicy: Never
  containers:
    - name: busybox
      image: busybox:1.36
      command: ["/bin/sh", "-c"]
      args:
        - |
          while true; do
            wget -q -O /dev/null -T 5 http://taskflow-scrape-svc:8000/tasks || true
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

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
El generador sólo creó archivos locales; no aplicó nada en el clúster.

CONSIGNA (anotaciones versus descubrimiento real):
1. Aplicá app.yaml, esperá el rollout y verificá /metrics y los endpoints.
2. Sin aplicar el ServiceMonitor, comprobá con polling que no hay target propio
   aunque el Pod tenga anotaciones prometheus.io/*.
3. Aplicá servicemonitor-scrape.yaml y esperá un target activo con health=up y
   up{namespace="taskflow-obs-scrape",job="taskflow-scrape-svc"} = 1.
4. Aplicá load-generator.yaml y verificá que taskflow_scrape_requests_total crece.
5. Explicá selector de Services, selector del Service a Pods, namespaceSelector,
   coincidencia del puerto http y target health.
6. Borrá el helper al terminar; el cleanup nunca elimina el stack compartido.

La respuesta ejecutable realiza los pasos y verificaciones con polling/timeouts.
=================================================================
EOF
