# Solución — `01_lab_metricas_prometheus_y_caos.sh`

**Script generador:** `scripts/04_observabilidad/01_lab_metricas_prometheus_y_caos.sh`
**Escenario creado en:** `/tmp/lab-observabilidad`
**Tema:** métricas con `prometheus_client`, PromQL, logs JSON en Loki/LogQL y alerta en Alertmanager.

**Requisitos:** clúster con **kube-prometheus-stack** instalado (CRDs de
`monitoring.coreos.com/v1` + namespace `monitoring`).

```bash
kubectl get ns monitoring
kubectl get crd prometheusrules.monitoring.coreos.com
```

> Si no lo tenés:
> ```bash
> helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
> helm repo update
> helm install monitoring prometheus-community/kube-prometheus-stack -n monitoring --create-namespace
> ```

---

## 1. Generar el escenario

```bash
bash scripts/04_observabilidad/01_lab_metricas_prometheus_y_caos.sh
cd /tmp/lab-observabilidad
ls     # metrics-generator.yaml  prometheus-rule-taskflow.yaml
```

### Qué expone la app

| Métrica | Tipo | Labels | Descripción |
|---|---|---|---|
| `taskflow_http_requests_total` | Counter | `method`, `status` | Conteo de requests (`200` / `500`) |
| `taskflow_http_duration_seconds` | Histogram | — | Latencia (buckets, + `sum`/`count`) |

Además emite **logs JSON** por stdout: `{"level": "ERROR|INFO", "path": ..., "status": ...}`.
El error es intencional: `random.random() < 0.15` ⇒ **~15 % de 500** (umbral de la alerta: 10 %).

---

## 2. Paso 1 — desplegar la app instrumentada

```bash
kubectl apply -f metrics-generator.yaml
kubectl -n taskflow-obs get deploy,pods,svc
kubectl -n taskflow-obs wait --for=condition=Available deploy/taskflow-metrics-app --timeout=180s
```

> ⚠️ El contenedor hace `pip install prometheus_client` en el arranque: tarda ~20-60 s
> la primera vez (imagen base es `python:3.12-slim`, sin la librería).

Verificar el endpoint de métricas (port-forward):

```bash
kubectl -n taskflow-obs port-forward svc/taskflow-metrics-svc 8000:8000 &
sleep 3
curl -s http://localhost:8000/metrics | grep -E '^taskflow_(http_requests_total|http_duration_seconds)' | head -20
```

Salida esperada:

```
# HELP taskflow_http_requests_total Total requests
# TYPE taskflow_http_requests_total counter
taskflow_http_requests_total{method="GET",status="200"} 3.0
taskflow_http_requests_total{method="GET",status="500"} 1.0
taskflow_http_duration_seconds_bucket{le="0.005"} 1.0
...
# HELP taskflow_http_duration_seconds ...
```

> Las anotaciones `prometheus.io/scrape/port/path` del Pod son **sólo un hint** para
> el ServiceMonitor/PodMonitor o el scrape estático; verificá que tu Prometheus tenga
> un `PodMonitor`/`ServiceMonitor` que los respete.

---

## 3. Paso 2 — generar tráfico continuo

```bash
kubectl -n taskflow-obs run loadgen --rm -it \
  --image=busybox:1.36 --restart=Never -- \
  sh -c 'while true; do wget -qO- http://taskflow-metrics-svc:8000/tasks; sleep 0.2; done'
```

- `--rm -it` → el pod temporal se borra al salir (**Ctrl+C** para terminar).
- Sin `sleep` suficiente, PromQL con ventana de 2 min no tiene datos.

Versión no bloqueante (otra terminal / background):

```bash
kubectl -n taskflow-obs run loadgen2 --rm --restart=Never --image=busybox:1.36 -- \
  sh -c 'while true; do wget -qO- http://taskflow-metrics-svc:8000/tasks; sleep 0.2; done' &
```

Comprobar que el contador crece:

```bash
kubectl -n taskflow-obs logs deploy/taskflow-metrics-app -f | head -20
curl -s http://localhost:8000/metrics | grep 'requests_total{.*status="500"'
```

---

## 4. Paso 3 — PromQL en Grafana (Explore → datasource Prometheus)

Levantá Grafana:

```bash
kubectl -n monitoring get svc | grep -i grafana
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
# usuario admin / contraseña: kubectl -n monitoring get secret monitoring-grafana -o jsonpath="{.data.admin-password}" | base64 -d
```

Abrí **Explore** y elegí el datasource **Prometheus**. Consultas:

### 4.1 — Tasa de errores (error rate)

```promql
sum(rate(taskflow_http_requests_total{status="500"}[2m]))
/
sum(rate(taskflow_http_requests_total[2m]))
```

**Si querés el % en pantalla**, multiplicá por 100:

```promql
100 * (
  sum(rate(taskflow_http_requests_total{status="500"}[2m]))
  /
  sum(rate(taskflow_http_requests_total[2m]))
)
```

> Como el código falla el ~15 % del tiempo, esta curva debe fluctuar **por encima de
> 0.10 (10 %)** ⇒ la alerta se va a disparar.

Versión con umbral para graficar (devuelve 1 = en alerta, 0 = ok):

```promql
(
  sum(rate(taskflow_http_requests_total{status="500"}[2m]))
  /
  sum(rate(taskflow_http_requests_total[2m]))
) > 0.10
```

### 4.2 — Latencia P95

```promql
histogram_quantile(0.95, sum by (le) (rate(taskflow_http_duration_seconds_bucket[2m])))
```

> ⚠️ **Sin `sum by (le)` no funciona**: `histogram_quantile` exige el vector agrupado
> por `le`. El lab duerme `random.uniform(0.05, 0.4)`, así que el P95 debe quedar en el
> rango **~0.35 – 0.40 s**.

Variantes útiles:

```promql
# P50 y P99 en un solo gráfico
histogram_quantile(0.50, sum by (le) (rate(taskflow_http_duration_seconds_bucket[2m])))
histogram_quantile(0.99, sum by (le) (rate(taskflow_http_duration_seconds_bucket[2m])))

# RPS totales
sum(rate(taskflow_http_requests_total[2m]))

# Proporción de errores por status (estado estable / stacked)
sum by (status) (rate(taskflow_http_requests_total[2m]))
```

Si la serie sale vacía, bajá la ventana a `[1m]` o esperá ~2 min de datos:

```promql
up{job=~".*taskflow.*"}   # ¿scrapea algo con ese nombre?
```

---

## 5. Paso 4 — logs JSON en Loki (Explore → datasource Loki)

```bash
kubectl -n monitoring get svc | grep -i loki
kubectl -n monitoring port-forward svc/monitoring-loki 3100:3100   # opcional, para inspección
```

En Grafana → **Explore** → datasource **Loki**:

```logql
{namespace="taskflow-obs"} | json | level="ERROR"
```

Desglose:

| Fragmento | Qué hace |
|---|---|
| `{namespace="taskflow-obs"}` | *stream selector* (labels del Pod) |
| `\| json` | parsea el stdout JSON a campos (`level`, `path`, `status`) |
| `level="ERROR"` | filtro sobre el campo parseado |

Útiles:

```logql
{namespace="taskflow-obs"} | json                    # todos, con campos expandidos
{namespace="taskflow-obs"} | json | path="/error"     # sólo /error
{namespace="taskflow-obs"} | json | line_format "{{.level}} {{.status}} {{.path}}"
{namespace="taskflow-obs"} | json | status="500"      # por status
{namespace="taskflow-obs"} |~ "(?i)error"             # grep sobre la línea cruda
```

Sin el `| json`, `level="ERROR"` da error o cero resultados, porque `level` **no es
un label de Kubernetes**, es contenido del log.

Si Loki no tiene datos, revisá el scrape del log:

```bash
kubectl -n monitoring logs deploy/monitoring-promtail -c promtail --tail=20 2>/dev/null \
 || kubectl -n monitoring logs daemonset/promtail --tail=20
```

---

## 6. Paso 5 — alerta en Alertmanager

```bash
kubectl apply -f prometheus-rule-taskflow.yaml
kubectl -n monitoring get prometheusrule taskflow-alerts
kubectl -n monitoring get prometheusrule taskflow-alerts -o yaml | grep -A12 'spec:'
```

Regla aplicada:

```yaml
alert: TaskFlowHighErrorRate
expr: |
  sum(rate(taskflow_http_requests_total{status="500"}[2m]))
  /
  sum(rate(taskflow_http_requests_total[2m])) > 0.10
for: 1m
labels: { severity: critical }
annotations:
  summary: "Tasa de errores HTTP 500 superior al 10% en TaskFlow"
```

### Verificar que Prometheus la cargó

```bash
kubectl -n monitoring port-forward svc/monitoring-prometheus 9090:9090 &
```

- UI → **Status → Rules**: debe figurar `taskflow.rules` → `TaskFlowHighErrorRate`
- API:

```bash
curl -s http://localhost:9090/api/v1/rules | python3 -m json.tool | grep -A6 TaskFlow
curl -s 'http://localhost:9090/api/v1/query?query=ALERTS' | python3 -m json.tool
```

Esperá `for: 1m` con tráfico corriendo y:

```bash
curl -s 'http://localhost:9090/api/v1/query?query=ALERTS{alertname="TaskFlowHighErrorRate"}' | python3 -m json.tool
# → "value": [..., "firing"]
```

### Verificar en Alertmanager

```bash
kubectl -n monitoring get svc | grep -i alertmanager
kubectl -n monitoring port-forward svc/monitoring-alertmanager 9093:9093
```

Abrí `http://localhost:9093` → debe aparecer **TaskFlowHighErrorRate [critical]**.

Si querés confirmar por CLI:

```bash
kubectl -n monitoring exec -it deploy/monitoring-alertmanager -- \
  wget -qO- http://localhost:9093/api/v2/alerts | python3 -m json.tool
```

### Verificar por logs del sender (si no hay webhook configurado)

```bash
kubectl -n monitoring logs deploy/monitoring-kube-prometheus-operator --tail=50
kubectl -n monitoring get prometheusrule -A
```

> Sin un receiver (`webhook_configs` / `email_configs`) en la `AlertmanagerConfig`,
> la alerta **se muestra** en la UI pero no se envía a ningún canal. Para Slack/PagerDuty
> creá un `AlertmanagerConfig` (CRD de la v2) o editá el secreto de configuración.

### Probar la alerta a mano (sin esperar al tráfico)

```bash
# Escala de tráfico al máximo para dispararla rápido
kubectl -n taskflow-obs scale deploy/taskflow-metrics-app --replicas=2
# ...o provocá la ruta de error forzada
kubectl -n taskflow-obs run hit --rm -it --restart=Never --image=busybox:1.36 -- \
  sh -c 'while true; do wget -qO- http://taskflow-metrics-svc:8000/error; done'
```

---

## 7. Checklist de la consigna

- [x] App instrumentada con `prometheus_client` desplegada
- [x] Métricas: Counter (`..._requests_total`) + Histogram (`..._duration_seconds`)
- [x] Logs JSON estructurados emitidos por stdout
- [x] Tráfico continuo desde un Pod efímero
- [x] PromQL de error rate y de latencia P95
- [x] LogQL con `| json` y filtro `level="ERROR"`
- [x] `PrometheusRule` aplicado y `TaskFlowHighErrorRate` en Alertmanager

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `no matches for kind "PrometheusRule"` | Falta la CRD de kube-prometheus-stack | Instalá el chart primero |
| `error querying Prometheus: no Prometheus container found` | Port-forward al svc incorrecto | `kubectl -n monitoring get svc` y verificá el nombre |
| `histogram_quantile` devuelve `NaN` | Falta `sum by (le)` | Agrupá siempre por `le` |
| Query vacía en Prometheus | La app no expone `/metrics` o no hay tráfico | `curl localhost:8000/metrics` + `loadgen` |
| Loki sin resultados | Falta `\| json`, o Promtail no scrapea | Probá `{namespace="taskflow-obs"}` solo |
| La alerta no aparece en Alertmanager | `for: 1m` + falta tráfico / `release` label | Esperá 2 min con el `loadgen` activo |
| `pip install` al inicio y CrashLoop | Red del clúster o PyPI lento | Revisá `kubectl logs` del pod; esperá el primer pull |

---

## 9. Limpieza

```bash
kubectl -n taskflow-obs delete -f metrics-generator.yaml --ignore-not-found
kubectl -n monitoring delete -f prometheus-rule-taskflow.yaml --ignore-not-found
kubectl -n taskflow-obs delete ns taskflow-obs --ignore-not-found --wait=false
cd /
rm -rf /tmp/lab-observabilidad
```
