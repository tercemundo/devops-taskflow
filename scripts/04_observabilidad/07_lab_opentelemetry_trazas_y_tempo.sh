#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-observabilidad-tracing"
EXPECTED_WORK_DIR="/tmp/lab-observabilidad-tracing"
NS="taskflow-obs-tracing"
EXPECTED_NS="taskflow-obs-tracing"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$NS" == "$EXPECTED_NS" \
  && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: objeto o ruta inesperada; no se escribe ni borra nada: $NS / $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > tracing-app.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-obs-tracing
  labels:
    app.kubernetes.io/part-of: taskflow-obs07
    app.kubernetes.io/managed-by: taskflow-labs
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: taskflow-obs07-code
  namespace: taskflow-obs-tracing
  labels:
    app: taskflow-obs07
    app.kubernetes.io/part-of: taskflow-obs07
data:
  app.py: |
    import json
    import time
    from pathlib import Path

    from opentelemetry import trace
    from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
    from opentelemetry.sdk.resources import Resource
    from opentelemetry.sdk.trace import TracerProvider
    from opentelemetry.sdk.trace.export import SimpleSpanProcessor
    from opentelemetry.sdk.trace.sampling import ALWAYS_ON
    from opentelemetry.trace import Status, StatusCode

    SERVICE_NAME = "taskflow-obs07"
    READY_FILE = Path("/tmp/taskflow-obs07.ready")

    resource = Resource.create(
        {
            "service.name": SERVICE_NAME,
            "service.version": "1.0.0",
            "service.namespace": "taskflow",
            "deployment.environment": "lab",
        }
    )
    provider = TracerProvider(resource=resource, sampler=ALWAYS_ON)
    # SimpleSpanProcessor exporta cada span al terminar: es síncrono y facilita
    # el aprendizaje. En producción suele preferirse BatchSpanProcessor.
    provider.add_span_processor(SimpleSpanProcessor(OTLPSpanExporter(timeout=10)))
    trace.set_tracer_provider(provider)
    tracer = trace.get_tracer("taskflow.obs07", "1.0.0")


    def reservar_inventario(order_id):
        with tracer.start_as_current_span("taskflow.inventario.reservar") as span:
            span.set_attribute("taskflow.order.id", order_id)
            span.set_attribute("taskflow.inventory.sku", "SKU-OBS07")
            span.set_attribute("taskflow.inventory.units", 1)
            span.add_event("inventario.reservado", {"inventory.result": "reserved"})
            time.sleep(0.03)
            span.set_status(Status(StatusCode.OK))


    def persistir_pedido(order_id):
        with tracer.start_as_current_span("taskflow.pedido.persistir") as span:
            span.set_attribute("taskflow.order.id", order_id)
            span.set_attribute("taskflow.persistence.system", "simulated")
            span.add_event("pedido.persistido", {"persistence.result": "ok"})
            time.sleep(0.02)
            span.set_status(Status(StatusCode.OK))


    # La sonda sólo pasa después de instalar el SDK y construir el exporter.
    READY_FILE.write_text("ready\n", encoding="utf-8")

    while True:
        order_id = f"order-{time.time_ns()}"
        with tracer.start_as_current_span("taskflow.pedido.procesar") as root:
            trace_id = format(root.get_span_context().trace_id, "032x")
            root.set_attribute("taskflow.order.id", order_id)
            root.set_attribute("taskflow.business.flow", "checkout")
            root.set_attribute("taskflow.order.channel", "lab")
            root.set_attribute("taskflow.order.amount", 125.50)
            root.add_event("pedido.recibido", {"order.channel": "lab"})
            reservar_inventario(order_id)
            persistir_pedido(order_id)
            root.add_event("pedido.confirmado", {"order.status": "confirmed"})
            root.set_status(Status(StatusCode.OK))

        # No hay credenciales en estos logs: sólo identificadores del ejercicio.
        if provider.force_flush(timeout_millis=10000):
            print(
                json.dumps(
                    {
                        "level": "INFO",
                        "msg": "traza_exportada",
                        "service.name": SERVICE_NAME,
                        "trace_id": trace_id,
                        "order_id": order_id,
                        "expected_spans": 3,
                    },
                    separators=(",", ":"),
                ),
                flush=True,
            )
        else:
            print(
                json.dumps(
                    {
                        "level": "WARN",
                        "msg": "export_flush_timeout",
                        "trace_id": trace_id,
                        "order_id": order_id,
                    },
                    separators=(",", ":"),
                ),
                flush=True,
            )
        time.sleep(5)
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: taskflow-obs07
  namespace: taskflow-obs-tracing
  labels:
    app: taskflow-obs07
    app.kubernetes.io/part-of: taskflow-obs07
spec:
  replicas: 1
  selector:
    matchLabels:
      app: taskflow-obs07
  template:
    metadata:
      labels:
        app: taskflow-obs07
        app.kubernetes.io/part-of: taskflow-obs07
    spec:
      containers:
        - name: app
          image: python:3.12-slim
          imagePullPolicy: IfNotPresent
          command: ["sh", "-c"]
          args:
            - |
              python3 -m pip install --disable-pip-version-check --no-cache-dir -q \
                opentelemetry-sdk==1.29.0 \
                opentelemetry-exporter-otlp-proto-http==1.29.0 \
                && exec python3 /opt/taskflow/app.py
          env:
            - name: PYTHONUNBUFFERED
              value: "1"
            - name: OTEL_EXPORTER_OTLP_TRACES_ENDPOINT
              value: "http://tempo.monitoring.svc:4318/v1/traces"
            - name: OTEL_EXPORTER_OTLP_PROTOCOL
              value: "http/protobuf"
          startupProbe:
            exec:
              command: ["sh", "-c", "test -f /tmp/taskflow-obs07.ready"]
            periodSeconds: 5
            timeoutSeconds: 3
            failureThreshold: 60
          readinessProbe:
            exec:
              command: ["sh", "-c", "test -f /tmp/taskflow-obs07.ready"]
            periodSeconds: 10
            timeoutSeconds: 3
            failureThreshold: 3
          resources:
            requests:
              cpu: 50m
              memory: 64Mi
            limits:
              cpu: 500m
              memory: 256Mi
          volumeMounts:
            - name: code
              mountPath: /opt/taskflow
              readOnly: true
      volumes:
        - name: code
          configMap:
            name: taskflow-obs07-code
EOF

cat <<'EOF' > tempo-client.yaml
apiVersion: v1
kind: Pod
metadata:
  name: taskflow-obs07-client
  namespace: taskflow-obs-tracing
  labels:
    app: taskflow-obs07-client
    app.kubernetes.io/part-of: taskflow-obs07
spec:
  restartPolicy: Always
  containers:
    - name: python
      image: python:3.12-slim
      imagePullPolicy: IfNotPresent
      command: ["sh", "-c", "while true; do sleep 3600; done"]
      resources:
        requests:
          cpu: 10m
          memory: 32Mi
        limits:
          cpu: 100m
          memory: 128Mi
EOF

cat <<'EOF' > grafana-tempo-datasource.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: grafana-datasource-taskflow-obs07-tempo
  namespace: monitoring
  labels:
    grafana_datasource: "1"
    app.kubernetes.io/part-of: taskflow-obs07
    app.kubernetes.io/managed-by: taskflow-labs
data:
  taskflow-obs07-tempo.yaml: |
    apiVersion: 1
    datasources:
      - name: TaskFlow Tempo OBS07
        uid: taskflow-obs07-tempo
        type: tempo
        access: proxy
        url: http://tempo.monitoring.svc:3200
        isDefault: false
        editable: false
        jsonData:
          httpMethod: GET
EOF

cat <<'EOF' > query_tempo.py
#!/usr/bin/env python3
"""Consulta y valida una traza del lab usando sólo la stdlib de Python."""

import json
import re
import sys
from urllib import error, request

EXPECTED_SERVICE = "taskflow-obs07"
EXPECTED_ROOT = "taskflow.pedido.procesar"
EXPECTED_SPAN_NAMES = sorted(
    [
        EXPECTED_ROOT,
        "taskflow.inventario.reservar",
        "taskflow.pedido.persistir",
    ]
)
EXPECTED_EVENTS = {
    "pedido.recibido",
    "inventario.reservado",
    "pedido.persistido",
    "pedido.confirmado",
}


def fail(message):
    print(f"AVISO: {message}", file=sys.stderr)
    return 2


def attribute_value(value):
    if not isinstance(value, dict):
        return value
    for key in ("stringValue", "intValue", "doubleValue", "boolValue"):
        if key in value:
            return value[key]
    return None


def attributes(items):
    result = {}
    for item in items or []:
        if isinstance(item, dict) and "key" in item:
            result[item["key"]] = attribute_value(item.get("value"))
    return result


def batch_spans(batch):
    """Admite nombres de campos OTLP actuales y de versiones anteriores."""
    groups = []
    for field in ("scopeSpans", "instrumentationLibrarySpans"):
        value = batch.get(field)
        if isinstance(value, list):
            groups.extend(value)
    spans = []
    for group in groups:
        if not isinstance(group, dict):
            continue
        for span in group.get("spans") or []:
            if isinstance(span, dict):
                spans.append(span)
    return spans


def main():
    if len(sys.argv) != 3:
        return fail("uso: query_tempo.py TRACE_ID_HEX ORDER_ID")
    trace_id, expected_order_id = sys.argv[1], sys.argv[2]
    if not re.fullmatch(r"[0-9a-f]{32}", trace_id):
        return fail("trace_id inválido: se esperaban 32 caracteres hexadecimales")
    if not re.fullmatch(r"order-[0-9]+", expected_order_id):
        return fail("order_id inválido")

    url = f"http://tempo.monitoring.svc:3200/api/traces/{trace_id}"
    # No usar proxies de entorno: el único destino es el Service interno de Tempo.
    opener = request.build_opener(request.ProxyHandler({}))
    api_request = request.Request(url, headers={"Accept": "application/json"})
    try:
        with opener.open(api_request, timeout=5) as response:
            payload = json.load(response)
    except error.HTTPError as exc:
        return fail(f"Tempo respondió HTTP {exc.code}; la traza puede no estar indexada aún")
    except (error.URLError, TimeoutError, OSError) as exc:
        return fail(f"no se pudo consultar Tempo: {type(exc).__name__}")
    except (ValueError, UnicodeError):
        return fail("Tempo no devolvió un JSON OTLP válido")

    batches = payload.get("batches") if isinstance(payload, dict) else None
    if not isinstance(batches, list):
        return fail("la respuesta todavía no contiene batches")

    service_seen = False
    spans = []
    for batch in batches:
        if not isinstance(batch, dict):
            continue
        resource = batch.get("resource")
        if not isinstance(resource, dict):
            resource = {}
        resource_attributes = attributes(resource.get("attributes"))
        if resource_attributes.get("service.name") == EXPECTED_SERVICE:
            service_seen = True
            spans.extend(batch_spans(batch))

    if not service_seen:
        return fail(f"no aparece el recurso service.name={EXPECTED_SERVICE}")

    span_names = sorted(span.get("name", "") for span in spans)
    if len(spans) != 3 or span_names != EXPECTED_SPAN_NAMES:
        return fail(
            f"traza incompleta o inesperada: spans={len(spans)}, nombres={span_names}"
        )

    roots = [span for span in spans if span.get("name") == EXPECTED_ROOT]
    if len(roots) != 1:
        return fail("no hay exactamente un span raíz esperado")
    root_attributes = attributes(roots[0].get("attributes"))
    business_flow = root_attributes.get("taskflow.business.flow")
    order_id = root_attributes.get("taskflow.order.id")
    if business_flow != "checkout":
        return fail("falta taskflow.business.flow=checkout en el span raíz")
    if order_id != expected_order_id:
        return fail("taskflow.order.id no coincide con el pedido capturado en logs")

    event_names = {
        event.get("name")
        for span in spans
        for event in span.get("events") or []
        if isinstance(event, dict)
    }
    if not EXPECTED_EVENTS.issubset(event_names):
        missing = sorted(EXPECTED_EVENTS - event_names)
        return fail(f"faltan eventos en la traza: {missing}")

    # Salida breve y sin credenciales para que bash pueda hacer checks exactos.
    print(f"service.name={EXPECTED_SERVICE}")
    print(f"span_count={len(spans)}")
    print(f"taskflow.business.flow={business_flow}")
    print(f"taskflow.order.id={order_id}")
    print(f"event_count={len(event_names)}")
    print(f"trace_id={trace_id}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (OpenTelemetry SDK, OTLP HTTP/protobuf, Tempo y Grafana):"
echo "1. Verifica tempo.monitoring.svc (3200 y 4318) y monitoring-grafana:80."
echo "2. Aplica tracing-app.yaml y espera taskflow-obs07 Ready; la app genera 3 spans por traza."
echo "3. Captura trace_id y order_id de un log traza_exportada."
echo "4. Aplica tempo-client.yaml y consulta con polling GET /api/traces/<id> en Tempo:3200"
echo "   mediante query_tempo.py; valida service.name, 3 spans, atributos y eventos."
echo "5. Aplica grafana-tempo-datasource.yaml; el sidecar usa grafana_datasource=1."
echo "6. Explora la traza por Trace ID en el datasource TaskFlow Tempo OBS07."
echo "Respuesta: soluciones/04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.answers.sh"
echo "Limpieza: cleanup/04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.cleanup.sh"
echo "NO borres Tempo, Grafana ni otros recursos compartidos de monitoring."
echo "================================================================="
