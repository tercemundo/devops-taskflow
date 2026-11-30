# Solución — `01_lab_metricas_prometheus_y_caos.sh`

**Generador:** `scripts/04_observabilidad/01_lab_metricas_prometheus_y_caos.sh`

**Respuesta ejecutable:** `soluciones/04_observabilidad/01_lab_metricas_prometheus_y_caos.answers.sh`

**Escenario local:** `/tmp/lab-observabilidad`

**Namespace:** `taskflow-obs`

El lab combina un **Counter**, un **Histogram**, scrape real mediante
`ServiceMonitor`, logs JSON en Loki y una alerta efectiva en Prometheus y
Alertmanager. El tráfico tiene **25 % de errores deterministas**: tres `/tasks`
(HTTP 200) y un `/error` (HTTP 500), aproximadamente a 4 RPS. No depende de
`random` ni de una proporción estadística que pueda no cumplirse.

## 1. Requisitos y stack compartido

Se necesita `kubectl`, `python3` para leer las respuestas JSON y el stack ya
instalado en `monitoring`:

| Componente | Service |
|---|---|
| Prometheus | `monitoring-kube-prometheus-prometheus:9090` |
| Alertmanager | `monitoring-kube-prometheus-alertmanager:9093` |
| Grafana | `monitoring-grafana:80` |
| Loki | `loki:3100` |

Comprobación de requisitos, sin mostrar credenciales:

```bash
kubectl cluster-info
kubectl get crd servicemonitors.monitoring.coreos.com prometheusrules.monitoring.coreos.com
kubectl -n monitoring get svc \
  monitoring-kube-prometheus-prometheus \
  monitoring-kube-prometheus-alertmanager \
  monitoring-grafana loki
```

El `ServiceMonitor` y la `PrometheusRule` tienen la label
**`release: monitoring`**, necesaria para que este Prometheus los seleccione.
El lab no cambia selectores, Secrets, configmaps ni receivers del stack.

## 2. Generar los manifiestos

```bash
bash scripts/04_observabilidad/01_lab_metricas_prometheus_y_caos.sh
cd /tmp/lab-observabilidad
ls
# app.py  load-generator.yaml  metrics-generator.yaml
# prometheus-rule-taskflow.yaml  servicemonitor-taskflow.yaml
```

El generador **sólo escribe en `/tmp/lab-observabilidad`**; no ejecuta
`kubectl`, no aplica recursos y no instala paquetes. La aplicación usa
`python:3.12-alpine` y únicamente la biblioteca estándar: no hay `pip install`
en el arranque.

### Métricas y rutas

| Ruta | Resultado | Efecto |
|---|---|---|
| `/tasks`, `/ok` | HTTP 200, demora aproximada de 50 ms | Incrementa Counter e Histogram; log `INFO` |
| `/error` | HTTP 500, demora aproximada de 200 ms | Incrementa ambos; log `ERROR` |
| `/metrics` | Exposición Prometheus | No altera las métricas de negocio |
| `/healthz` | HTTP 200 | Readiness/liveness |

Métricas expuestas:

- `taskflow_http_requests_total{method,status}`: **Counter**.
- `taskflow_http_duration_seconds_bucket{le}`: buckets acumulativos del
  **Histogram**, incluido `le="+Inf"`.
- `taskflow_http_duration_seconds_sum` y `_count`.

Cada request de negocio emite un JSON como el siguiente (los valores varían):

```json
{"level":"ERROR","path":"/error","status":500,"duration_seconds":0.201}
```

## 3. Aplicación y endpoint de métricas

```bash
kubectl apply -f metrics-generator.yaml
kubectl -n taskflow-obs rollout status deployment/taskflow-metrics-app --timeout=300s
kubectl -n taskflow-obs get pods,svc,endpoints -o wide
```

No hace falta un port-forward persistente. El proxy de Services del API server
permite consultar el endpoint directamente:

```bash
kubectl get --raw \
  /api/v1/namespaces/taskflow-obs/services/taskflow-metrics-svc:8000/proxy/metrics
```

Deben aparecer los `# TYPE` `counter` y `histogram`, ambas series de status
`200` y `500` (inicialmente en cero) y los buckets. El endpoint estar disponible
**no significa todavía que Prometheus lo esté scrapeando**.

## 4. Anotaciones versus ServiceMonitor

La plantilla del Pod contiene:

```yaml
prometheus.io/scrape: "true"
prometheus.io/port: "8000"
prometheus.io/path: "/metrics"
```

Esas anotaciones no bastan para este stack. El descubrimiento real se aplica con:

```bash
kubectl apply -f servicemonitor-taskflow.yaml
kubectl -n monitoring get servicemonitor taskflow-obs-servicemonitor -o yaml
```

Hay tres selecciones diferentes que deben coincidir:

1. `metadata.labels.release: monitoring`: permite que Prometheus cargue el
   `ServiceMonitor`.
2. `spec.namespaceSelector.matchNames: [taskflow-obs]`: busca Services fuera del
   namespace `monitoring`, donde reside el objeto.
3. `spec.selector.matchLabels`: selecciona el **Service** con
   `app=taskflow-metrics-app,scrape=enabled`. Separadamente, el selector del
   Service (`app=taskflow-metrics-app`) determina sus endpoints.

El endpoint usa `port: http`; ese nombre debe existir en `Service.spec.ports`.
La ruta `/metrics` y el intervalo de 15 segundos también se configuran allí.

Consultar los targets activos mediante el API proxy:

```bash
kubectl get --raw \
  '/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/targets?state=active' \
  | python3 -m json.tool
```

Conviene filtrar por `labels.namespace="taskflow-obs"` y
`labels.job="taskflow-metrics-svc"`. Se exige `health="up"` mediante polling;
la creación del CR y la primera recarga/scrape de Prometheus son asíncronas.

## 5. Tráfico controlado y regla de alerta

```bash
kubectl apply -f prometheus-rule-taskflow.yaml
kubectl apply -f load-generator.yaml
kubectl -n taskflow-obs wait --for=condition=Ready pod/taskflow-loadgen --timeout=180s
```

El helper es un único BusyBox con recursos limitados. Los HTTP 500 hacen que
`wget` devuelve error, por eso el bucle usa `|| true` y continúa con el patrón
controlado. La respuesta automática elimina este Pod al terminar y también lo
intenta eliminar si sale por error.

La regla se instala como `monitoring/taskflow-alerts`:

```promql
sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc",status="500"}[1m]))
/
clamp_min(sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc"}[1m])), 0.000001)
> 0.10
```

Debe permanecer por encima del umbral durante `for: 30s`. `clamp_min` sólo evita
una división por cero; no fabrica tráfico ni errores. La label de alerta
`lab=taskflow-obs` permite identificarla sin afectar otras alertas.

## 6. Consultas PromQL

Para usar el API proxy sin dejar procesos de port-forward:

```bash
prom_query() {
  local encoded
  encoded="$(python3 -c \
    'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1],safe=""))' "$1")"
  kubectl get --raw \
    "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=$encoded"
}
```

### 6.1 Proporción de errores

```bash
prom_query 'sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc",status="500"}[2m])) / sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc"}[2m]))'
```

La misma expresión en Grafana/Explore (datasource Prometheus) es:

```promql
sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc",status="500"}[2m]))
/
sum(rate(taskflow_http_requests_total{namespace="taskflow-obs",job="taskflow-metrics-svc"}[2m]))
```

Con el patrón sostenido debe superar `0.10` y aproximarse a `0.25`. Para mostrar
porcentaje se multiplica toda la división por `100`. La respuesta espera un
valor estrictamente mayor que `0.10`; no considera una serie vacía como éxito.

### 6.2 Latencia P95

```promql
histogram_quantile(
  0.95,
  sum by (le) (
    rate(taskflow_http_duration_seconds_bucket{namespace="taskflow-obs",job="taskflow-metrics-svc"}[2m])
  )
)
```

`sum by (le)` agrega las series conservando la frontera de cada bucket, que es
la label que necesita `histogram_quantile`. `rate` calcula el incremento por
segundo dentro de la ventana; el cuantil resultante se expresa en segundos.
También puede consultarse con `prom_query` usando la expresión en una sola línea.

### 6.3 Estado del scrape

```promql
up{namespace="taskflow-obs",job="taskflow-metrics-svc"}
```

`1` indica scrape exitoso; `0` indica que el target fue descubierto pero el
último scrape falló. Una serie ausente no equivale a `0`.

## 7. Logs JSON en Loki/LogQL

En Grafana/Explore, datasource Loki:

```logql
{namespace="taskflow-obs"} | json | level="ERROR"
```

- `{namespace="taskflow-obs"}` selecciona streams por la label de Kubernetes.
- `| json` extrae campos del contenido JSON.
- `level="ERROR"` filtra el campo extraído; `level` no es una label del stream.

También se puede consultar Loki por su Service proxy con
`/loki/api/v1/query_range`, codificando la consulta y usando `start`/`end` en
nanosegundos. La respuesta automática hace esto con polling y cuenta valores,
sin imprimir logs ni credenciales. Si no hay resultados, primero se prueba el
selector `{namespace="taskflow-obs"}` para separar un problema de ingesta de un
problema de parseo.

## 8. Alerta en Prometheus y Alertmanager

En Prometheus, la alerta pendiente aparece en `ALERTS` con
`alertstate="pending"`; después del `for` debe quedar:

```promql
ALERTS{alertname="TaskFlowHighErrorRate",alertstate="firing",lab="taskflow-obs"}
```

```bash
prom_query 'ALERTS{alertname="TaskFlowHighErrorRate",alertstate="firing",lab="taskflow-obs"}'
```

La recepción en Alertmanager se comprueba por su API v2:

```bash
kubectl get --raw \
  /api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-alertmanager:9093/proxy/api/v2/alerts \
  | python3 -m json.tool
```

Debe existir una alerta con `alertname=TaskFlowHighErrorRate`,
`lab=taskflow-obs` y `status.state=active`. Que aparezca en la UI no implica que
haya un receptor externo configurado; este lab verifica la llegada a
Alertmanager, no envía notificaciones ni modifica receivers.

## 9. Respuesta automática

Desde la raíz del repositorio:

```bash
bash soluciones/04_observabilidad/01_lab_metricas_prometheus_y_caos.answers.sh
```

La respuesta genera los archivos si faltan, aplica únicamente los recursos del
lab y usa rollout/readiness más polling con timeouts para comprobar:

- esquema Counter/Histogram y HTTP 500 directos;
- target activo, `health=up` y métrica `up`;
- Counter presente en Prometheus, error rate `> 0.10` y P95 positivo;
- resultados de `{namespace="taskflow-obs"} | json | level="ERROR"`;
- `TaskFlowHighErrorRate` firing y activa en Alertmanager;
- eliminación del helper de tráfico.

No hay esperas cortas asumidas como suficientes ni validaciones basadas en una
probabilidad. Cualquier timeout o verificación falsa produce salida distinta de
cero. Los objetos del stack compartido sólo se leen mediante sus APIs.

## 10. Limpieza

```bash
bash cleanup/04_observabilidad/01_lab_metricas_prometheus_y_caos.cleanup.sh
```

El cleanup es idempotente, espera cada borrado y verifica la guarda
`taskflow.io/lab=observabilidad-01`. Elimina sólo:

- `monitoring/taskflow-obs-servicemonitor` (`ServiceMonitor`);
- `monitoring/taskflow-alerts` (`PrometheusRule`);
- el helper y el namespace `taskflow-obs` con sus recursos;
- `/tmp/lab-observabilidad`.

Nunca elimina Prometheus, Alertmanager, Grafana, Loki, otros namespaces ni otros
`ServiceMonitor`/`PrometheusRule`. Si un objeto con el mismo nombre no tiene la
guarda de propiedad, lo preserva y reporta el problema.
