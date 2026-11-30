#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad-alertmanager"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-alertmanager"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs-alerts
  labels:
    app.kubernetes.io/part-of: taskflow-observabilidad-04
EOF

# vector(1) hace que las dos alertas sean controladas y reproducibles. No se
# depende de tráfico, de una aplicación externa ni de notificaciones reales.
cat <<'EOF' > prometheus-rule.yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: taskflow-alertmanager-rules
  namespace: monitoring
  labels:
    release: monitoring
    app.kubernetes.io/part-of: taskflow-observabilidad-04
spec:
  groups:
    - name: taskflow-alertmanager.rules
      interval: 15s
      rules:
        - alert: TaskFlowObsCritical
          expr: vector(1)
          for: 20s
          labels:
            severity: critical
            namespace: monitoring
            taskflow_lab: observabilidad-04
            taskflow_inhibition_key: shared
            taskflow_route: demo
          annotations:
            summary: "Alerta crítica controlada del laboratorio 04"
            description: "Fuente de inhibición; no representa un incidente real."
        - alert: TaskFlowObsWarning
          expr: vector(1)
          for: 20s
          labels:
            severity: warning
            namespace: monitoring
            taskflow_lab: observabilidad-04
            taskflow_inhibition_key: shared
            taskflow_route: demo
          annotations:
            summary: "Alerta warning controlada del laboratorio 04"
            description: "Objetivo de inhibición mientras la crítica está firing."
EOF

# Los receivers no tienen webhook_configs, email_configs ni otros notificadores:
# son receivers no-op seguros. La inhibición se limita a taskflow_lab y a la key
# compartida por estas dos alertas, nunca a alertas de otros laboratorios.
cat <<'EOF' > alertmanager-config.yaml
apiVersion: monitoring.coreos.com/v1alpha1
kind: AlertmanagerConfig
metadata:
  name: taskflow-alertmanager-routing
  namespace: monitoring
  labels:
    release: monitoring
    app.kubernetes.io/part-of: taskflow-observabilidad-04
spec:
  route:
    receiver: taskflow-obs-noop
    groupBy:
      - taskflow_lab
      - alertname
    groupWait: 5s
    groupInterval: 10s
    repeatInterval: 1h
    matchers:
      - name: taskflow_lab
        value: observabilidad-04
        matchType: =
    routes:
      - receiver: taskflow-obs-critical
        matchers:
          - name: severity
            value: critical
            matchType: =
      - receiver: taskflow-obs-warning
        matchers:
          - name: severity
            value: warning
            matchType: =
  receivers:
    - name: taskflow-obs-noop
    - name: taskflow-obs-critical
    - name: taskflow-obs-warning
  inhibitRules:
    - sourceMatch:
        - name: taskflow_lab
          value: observabilidad-04
          matchType: =
        - name: severity
          value: critical
          matchType: =
      targetMatch:
        - name: taskflow_lab
          value: observabilidad-04
          matchType: =
        - name: severity
          value: warning
          matchType: =
      equal:
        - taskflow_inhibition_key
EOF

# Helper propio y nombrado para POST/DELETE de silencios. Las lecturas usan el
# service proxy; este Pod se elimina en el cleanup y no abre puertos del host.
cat <<'EOF' > curl-helper.yaml
apiVersion: v1
kind: Pod
metadata:
  name: taskflow-obs-alertmanager-curl
  namespace: monitoring
  labels:
    app: taskflow-obs-alertmanager-curl
    app.kubernetes.io/part-of: taskflow-observabilidad-04
spec:
  restartPolicy: Never
  containers:
    - name: curl
      image: curlimages/curl:8.10.1
      command: ["sh", "-c"]
      args:
        - sleep 3600
      resources:
        requests:
          cpu: 10m
          memory: 16Mi
        limits:
          cpu: 100m
          memory: 64Mi
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Alertmanager: rutas, grouping, silencios e inhibición):"
echo "1. Aplica namespace.yaml, prometheus-rule.yaml y alertmanager-config.yaml."
echo "2. Espera TaskFlowObsCritical y TaskFlowObsWarning firing en Prometheus y Alertmanager."
echo "3. Comprueba que la crítica inhibe la warning por taskflow_inhibition_key=shared."
echo "4. Crea una silencio acotada sólo para TaskFlowObsCritical con comentario propio."
echo "5. Verifica silencedBy e inhibitedBy por separado; no uses webhooks ni notificaciones reales."
echo "6. El answers.sh guarda los IDs creados; el cleanup borra sólo esos IDs y sus objetos."
echo "================================================================="
