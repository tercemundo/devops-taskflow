#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad-loki"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-loki"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > log-generator.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs-logs
  labels:
    app.kubernetes.io/part-of: taskflow-obs05
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-log-generator
  namespace: taskflow-obs-logs
  labels:
    app: taskflow-log-generator
    app.kubernetes.io/part-of: taskflow-obs05
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-log-generator
  template:
    metadata:
      labels:
        app: taskflow-log-generator
        app.kubernetes.io/part-of: taskflow-obs05
      # No hay una label "level": ese dato existe únicamente dentro de cada JSON.
    spec:
      containers:
        - name: generator
          image: python:3.12-alpine
          command: ["python3", "-u", "-c"]
          args:
            - |
              import json
              import random
              import time

              eventos = [
                  ("INFO", "/api/tasks", "200", "request_completed"),
                  ("INFO", "/api/health", "200", "health_checked"),
                  ("WARN", "/api/tasks", "429", "rate_limited"),
                  ("ERROR", "/api/tasks", "500", "request_failed"),
                  ("ERROR", "/api/orders", "503", "upstream_failed"),
                  ("INFO", "/api/orders", "201", "request_completed"),
              ]
              secuencia = 0
              while True:
                  # Ruido deliberado: permite observar __error__=JSONParserErr.
                  if secuencia % 4 == 0:
                      print(f"ruido-no-json heartbeat={secuencia} worker=taskflow", flush=True)
                  if secuencia % 9 == 0:
                      # La palabra ERROR en texto crudo no crea un campo level.
                      print("ruido-no-json ERROR de texto: no es un evento JSON", flush=True)

                  level, path, status, event = eventos[secuencia % len(eventos)]
                  registro = {
                      "level": level,
                      "path": path,
                      "status": status,
                      "latency": round(random.uniform(0.015, 0.450), 3),
                      "event": event,
                  }
                  print(json.dumps(registro, ensure_ascii=False), flush=True)
                  secuencia += 1
                  time.sleep(1)
          resources:
            requests:
              cpu: 20m
              memory: 32Mi
            limits:
              cpu: 100m
              memory: 96Mi
EOF

cat <<'EOF' > consultas.logql
# Base: incluye JSON y ruido; usa labels de stream, no campos del JSON.
{namespace="taskflow-obs-logs"}

# Errores estructurados. __error__="" elimina líneas que no pudieron parsearse.
{namespace="taskflow-obs-logs"} | json | __error__="" | level="ERROR"

# Filtros combinados sobre campos parseados.
{namespace="taskflow-obs-logs"} | json | __error__="" | path="/api/tasks" | status="500"

# Métrica de logs por el campo level extraído del JSON (no es una label de stream).
sum by (level) (rate({namespace="taskflow-obs-logs"} | json | __error__="" [1m]))

# Texto crudo, formato de salida y métrica sobre un campo numérico (opcional).
{namespace="taskflow-obs-logs"} |~ '"level": "ERROR"'
{namespace="taskflow-obs-logs"} | json | __error__="" | line_format "{{.level}} {{.path}} status={{.status}} latency={{.latency}}s"
quantile_over_time(0.95, {namespace="taskflow-obs-logs"} | json | __error__="" | unwrap latency [1m])
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Loki, LogQL y métricas derivadas de logs):"
echo "1. Aplica log-generator.yaml y espera el Deployment taskflow-log-generator."
echo "2. Observa stdout: hay JSON con level/path/status/latency/event y ruido no JSON."
echo "3. Consulta Loki en svc loki.monitoring:3100 mediante un helper propio:"
echo "   - {namespace=\"taskflow-obs-logs\"}"
echo "   - ... | json | __error__=\"\" | level=\"ERROR\""
echo "   - ... | json | __error__=\"\" | path=\"/api/tasks\" | status=\"500\""
echo "4. Usa query_range con polling y valida entradas/valores numéricos, no sólo HTTP 200."
echo "5. Calcula: sum by(level)(rate({namespace=\"taskflow-obs-logs\"} | json | __error__=\"\" [1m]))."
echo "6. Prueba |~, line_format y unwrap; explica stream labels, parsing y cardinalidad."
echo "No agregues una label Kubernetes level: level proviene exclusivamente del JSON."
echo "================================================================="
