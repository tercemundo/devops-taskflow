# Solución — `03_lab_promql_recording_rules_y_slo.sh`

**Script generador:** `scripts/11_observabilidad/03_lab_promql_recording_rules_y_slo.sh`  
**Escenario creado en:** `/tmp/lab-observabilidad-slo`  
**Namespace de la aplicación:** `taskflow-obs-slo`  
**Tema:** scraping con `ServiceMonitor`, PromQL, recording rules y consumo de error budget.

## Requisitos y límites

Se necesita `kubectl`, `python3` y un clúster con kube-prometheus-stack. Este lab **no
instala** el stack ni modifica su configuración. Comprueba estos objetos antes de
empezar:

```bash
kubectl get ns monitoring
kubectl -n monitoring get svc \
  monitoring-kube-prometheus-prometheus \
  monitoring-kube-prometheus-alertmanager
kubectl get crd prometheusrules.monitoring.coreos.com \
  servicemonitors.monitoring.coreos.com
```

El Service de Prometheus es `monitoring-kube-prometheus-prometheus:9090`. Las
consultas de la respuesta ejecutable pasan por el **service proxy del apiserver**;
no se abre ningún `port-forward` persistente ni se muestran credenciales.

---

## 1. Generar el escenario

```bash
bash scripts/11_observabilidad/03_lab_promql_recording_rules_y_slo.sh
cd /tmp/lab-observabilidad-slo
ls
# prometheus-rule.yaml  servicemonitor.yaml  slo-app.yaml  slo-load-generator.yaml
```

El generador sólo escribe manifiestos. `slo-app.yaml` contiene el namespace, un
Deployment Python y su Service; `slo-load-generator.yaml` genera nueve requests
`/tasks` (HTTP 200) por cada `/error` (HTTP 500). La aplicación no instala paquetes:
expone el counter manualmente con la biblioteca estándar de Python.

| Métrica | Tipo | Labels propias | Significado |
|---|---|---|---|
| `taskflow_slo_http_requests_total` | Counter | `method`, `status`, `taskflow_lab` | Requests de negocio 200/500 |

`/metrics` y `/healthz` no incrementan el counter. Así, los scrapes de Prometheus no
alteran la proporción medida. El label `taskflow_lab="observabilidad-03"` evita
mezclar estos datos con otras aplicaciones.

---

## 2. Desplegar la aplicación y generar datos

```bash
kubectl create namespace taskflow-obs-slo \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f slo-app.yaml -f slo-load-generator.yaml
kubectl -n taskflow-obs-slo rollout status deploy/taskflow-slo-app --timeout=240s
kubectl -n taskflow-obs-slo rollout status deploy/taskflow-slo-load --timeout=180s
kubectl -n taskflow-obs-slo get pods,svc,endpoints -o wide
```

El load generator reintenta incluso cuando `/error` devuelve 500. El 500 es el dato
intencional del ejercicio, no un fallo del generador. La proporción esperada es
aproximadamente `500 / (200 + 500) = 1/10 = 0,10`.

### ServiceMonitor real

```bash
kubectl apply -f servicemonitor.yaml
kubectl -n monitoring get servicemonitor taskflow-slo-app -o yaml
```

El `ServiceMonitor` está en `monitoring` con `release: monitoring`, selecciona el
Service `app=taskflow-slo-app` y limita `namespaceSelector.matchNames` a
`taskflow-obs-slo`. Su endpoint usa el puerto nombrado `http`, `/metrics`, intervalo
de 15 s y timeout de 10 s. No basta con crear el CR: hay que comprobar que el target
esté activo y que el counter aparezca en Prometheus.

Para inspeccionar el target sin depender del nombre de `job` generado por una versión
concreta del chart:

```promql
up{namespace="taskflow-obs-slo",service="taskflow-slo-svc"}
```

Debe devolver `1`. Si no devuelve series, todavía no tiene sentido interpretar un
`rate` o un error ratio.

---

## 3. Consultar Prometheus por el service proxy

Definí el prefijo una sola vez:

```bash
PROM_PROXY='/api/v1/namespaces/monitoring/services/http:monitoring-kube-prometheus-prometheus:9090/proxy'
kubectl get --raw="${PROM_PROXY}/api/v1/rules" > /tmp/lab-observabilidad-slo/rules.json
python3 -m json.tool /tmp/lab-observabilidad-slo/rules.json | less
```

Para consultas PromQL hay que URL-encodear el parámetro. Este helper local no crea
ningún proceso persistente:

```bash
prom_query() {
  local query="$1" encoded
  encoded="$(python3 -c \
    'import sys; from urllib.parse import quote; print(quote(sys.argv[1], safe=""))' \
    "$query")"
  kubectl get --raw="${PROM_PROXY}/api/v1/query?query=${encoded}"
}

prom_query 'sum(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03"})'
prom_query 'sum(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03",status="500"})'
```

Esperá con polling hasta que ambas consultas tengan un valor positivo. La respuesta
`.answers.sh` hace esa espera y aborta en lugar de aprobar una consulta vacía.

---

## 4. Recording rules y PromQL

Aplicá las reglas propias:

```bash
kubectl apply -f prometheus-rule.yaml
kubectl -n monitoring get prometheusrule taskflow-slo-rules
kubectl get --raw="${PROM_PROXY}/api/v1/rules" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print([(g["name"], [r["name"] for r in g["rules"]]) for g in d["data"]["groups"] if g["name"] == "taskflow-slo.rules"])'
```

El grupo `taskflow-slo.rules` evalúa cada 15 s y contiene:

| Serie recording | Expresión conceptual |
|---|---|
| `taskflow_slo_requests_per_second` | `sum(rate(counter[2m]))` |
| `taskflow_slo_errors_per_second` | `sum(rate(counter{status="500"}[2m]))` |
| `taskflow_slo_error_ratio` | errores/s ÷ requests/s |
| `taskflow_slo_objective` | `vector(0.90)` |
| `taskflow_slo_error_budget` | `1 - objetivo` |
| `taskflow_slo_error_budget_consumed` | `error_ratio / error_budget` |
| `taskflow_slo_error_budget_remaining` | `1 - consumido` |

Las reglas recording guardan resultados como series nuevas. Se consultan como
cualquier métrica, por ejemplo:

```promql
taskflow_slo_requests_per_second
taskflow_slo_errors_per_second
taskflow_slo_error_ratio
taskflow_slo_objective
taskflow_slo_error_budget_consumed
taskflow_slo_error_budget_remaining
```

### `rate` frente a `increase`

- `rate(taskflow_slo_http_requests_total[2m])` estima el **incremento por segundo**
  en la ventana. Es la expresión adecuada para RPS.
- `increase(taskflow_slo_http_requests_total[2m])` estima el **incremento total en
  esos 120 segundos**. Para un counter ideal, `increase ≈ rate * 120`.
- Ambas funciones entienden resets de counters y extrapolan cuando los extremos de
  la ventana no coinciden exactamente con samples. No conviene calcular RPS restando
  dos valores crudos sin contemplar esos detalles.
- `[2m]` no significa que haya que esperar exactamente dos minutos para obtener cualquier
  valor, pero sí hacen falta suficientes samples dentro de la ventana. Con scraping de
  15 s, el polling evita confundir “sin datos todavía” con “cero requests”.

Consulta de contraste que ejecuta también la respuesta:

```promql
sum(increase(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03"}[2m]))
sum(increase(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03",status="500"}[2m]))
```

La proporción `increase_500 / increase_total` debe ser compatible con
`taskflow_slo_error_ratio`; no se exige igualdad bit a bit porque las reglas y las
consultas pueden evaluarse en instantes distintos.

Este escenario no agrega un histograma: el objetivo es centrar la práctica en tasas y
SLO. Si lo extendés con `taskflow_slo_http_duration_seconds_bucket`, el cuantil debe
agrupar por `le`:

```promql
histogram_quantile(0.95,
  sum by (le) (rate(taskflow_slo_http_duration_seconds_bucket[2m])))
```

Sin `sum by (le)` se pueden obtener resultados incorrectos o `NaN` cuando hay varias
series de buckets.

---

## 5. SLO y error budget: cálculo esperado

El objetivo del ejercicio es **90 % de requests exitosos**:

```text
objetivo                 = 0,90
error_ratio              = errores / requests
error_budget             = 1 - objetivo = 0,10
error_budget_consumido   = error_ratio / 0,10
error_budget_restante    = 1 - consumido
```

Con el tráfico 9:1, `error_ratio ≈ 0,10`, por lo que el presupuesto consumido debe
quedar cerca de `1` (100 %) y el restante cerca de `0`. Las fluctuaciones son normales
por el muestreo y por los distintos instantes de evaluación. Un valor negativo de
restante significa que se superó el presupuesto, no que la consulta sea inválida.

La fórmula de PromQL usada para el consumo es:

```promql
taskflow_slo_error_ratio / taskflow_slo_error_budget
```

En un SLO real se define también la ventana de cumplimiento (por ejemplo 30 días) y se
usan ventanas cortas/largas para alertar por velocidad de consumo. Aquí `[2m]` es sólo
una ventana didáctica para observar datos rápidamente; no representa un SLO mensual.

Si no hay requests, la división de errores/RPS puede quedar sin datos en vez de ser
cero. Eso es preferible a afirmar que el servicio cumple: primero hay que verificar
scraping, tráfico y series recording, como hace el `answers.sh`.

---

## 6. Respuesta automática y verificaciones

Desde la raíz del repositorio:

```bash
bash soluciones/11_observabilidad/03_lab_promql_recording_rules_y_slo.answers.sh
```

Si falta algún manifiesto, la respuesta ejecuta el setup. Luego:

1. crea sólo el namespace y los recursos `taskflow-slo-*`;
2. espera los Deployments y datos 200/500 reales;
3. hace polling de `/api/v1/rules` hasta encontrar las siete reglas saludables;
4. espera las siete series `taskflow_slo_*` con valores finitos;
5. comprueba `error_ratio = errores/RPS`, `presupuesto = 1 - objetivo`,
   `consumido = ratio/presupuesto` y `restante = 1 - consumido`;
6. contrasta `increase[2m]` con el ratio y termina con un checklist de código de salida.

No se considera éxito un vector vacío, `NaN` o una regla con `lastError`.

---

## 7. Errores comunes

| Problema | Causa probable | Revisión |
|---|---|---|
| No hay `taskflow_slo_http_requests_total` | ServiceMonitor no seleccionado o Pods sin endpoints | `get servicemonitor`, `get endpoints`, `up{namespace="taskflow-obs-slo"}` |
| El grupo no aparece en `/api/v1/rules` | Falta CRD, label `release` o Prometheus todavía no recargó | `get prometheusrule -o yaml`, esperar polling y revisar `lastError` |
| `error_ratio` vacío | No hay tráfico o aún no hay dos samples para `rate` | Esperar load generator y counter crudo positivo |
| Ratio lejano de 0,10 | Se consultó otra aplicación o el load generator no está activo | Filtrar `taskflow_lab`, revisar `taskflow-slo-load` |
| `NaN` en un cuantil al extender el lab | Buckets sin agrupar por `le` o histograma sin datos | `sum by (le)` y ventana con samples |
| Error de URL al consultar | PromQL sin URL-encodear o Service/puerto incorrectos | Usar el helper `prom_query` y el Service `...:9090` |

---

## 8. Limpieza

```bash
bash cleanup/11_observabilidad/03_lab_promql_recording_rules_y_slo.cleanup.sh
```

El cleanup tiene guardas de ruta/nombres, usa `--ignore-not-found`, espera los borrados
y verifica que desaparezca el namespace. Elimina únicamente:

- `taskflow-obs-slo` y sus Deployments, Service y Pods;
- `monitoring/PrometheusRule/taskflow-slo-rules`;
- `monitoring/ServiceMonitor/taskflow-slo-app`;
- `/tmp/lab-observabilidad-slo`.

No borra `monitoring`, Prometheus, Alertmanager, otras reglas, alertas o silencios.
