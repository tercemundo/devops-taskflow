# Solución — `05_lab_loki_logql_y_metricas_de_logs.sh`

**Script generador:** `scripts/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.sh`  
**Escenario creado en:** `/tmp/lab-observabilidad-loki`  
**Namespace propio:** `taskflow-obs-logs`  
**Tema:** logs JSON, ruido no JSON, `query_range`, parser LogQL, filtros y métricas de logs.

**Requisitos:** `kubectl`, `python3`, un clúster con colector de logs hacia Loki y el
Service compartido `monitoring/loki:3100`. No se instala ningún componente del stack.

```bash
kubectl cluster-info
kubectl -n monitoring get svc loki
```

El generador no modifica `monitoring`: sólo escribe manifiestos y consultas en `/tmp`.

---

## 1. Generar y desplegar el escenario

```bash
bash scripts/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.sh
cd /tmp/lab-observabilidad-loki
ls
# consultas.logql  log-generator.yaml

kubectl apply -f log-generator.yaml
kubectl -n taskflow-obs-logs rollout status deployment/taskflow-log-generator --timeout=240s
kubectl -n taskflow-obs-logs logs deployment/taskflow-log-generator --tail=12
```

La app emite un evento por segundo. Cada evento JSON tiene esta forma:

```json
{"level": "ERROR", "path": "/api/tasks", "status": "500", "latency": 0.231, "event": "request_failed"}
```

También emite líneas deliberadamente inválidas como JSON:

```text
ruido-no-json heartbeat=8 worker=taskflow
ruido-no-json ERROR de texto: no es un evento JSON
```

`latency` está expresada en **segundos**. Los seis eventos periódicos incluyen `INFO`,
`WARN` y `ERROR`, paths acotados y estados `200`, `201`, `429`, `500` y `503`. Así hay
resultados positivos sin depender de tráfico externo ni de una distribución aleatoria.

---

## 2. Helper propio para consultar Loki

No hace falta dejar un `port-forward` persistente. La respuesta ejecutable crea el Pod
`taskflow-loki-client` dentro del namespace del laboratorio:

```bash
kubectl -n taskflow-obs-logs run taskflow-loki-client \
  --image=curlimages/curl:8.10.1 --restart=Never \
  --command -- sh -c 'sleep 21600'
kubectl -n taskflow-obs-logs wait --for=condition=Ready pod/taskflow-loki-client --timeout=180s
```

La API de consulta por rango es:

```text
http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/query_range
```

Esta función codifica correctamente la consulta y usa los últimos cinco minutos:

```bash
loki_query() {
  local query="$1"
  local now start end
  now="$(date +%s)"
  start="$((now - 300))000000000"
  end="${now}000000000"

  kubectl -n taskflow-obs-logs exec taskflow-loki-client -- \
    curl --silent --show-error --fail --max-time 15 --get \
    http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/query_range \
    --data-urlencode "query=$query" \
    --data-urlencode "start=$start" \
    --data-urlencode "end=$end" \
    --data-urlencode "step=15" \
    --data-urlencode "limit=1000"
}
```

`start` y `end` se expresan como nanosegundos desde epoch. `query_range` es preferible
para este ejercicio porque permite observar una ventana mientras el colector aún está
incorporando logs. Un HTTP 200 no basta: hay que validar `status: "success"`, el
`resultType` y que existan entradas o muestras numéricas.

---

## 3. Selector base con polling

```logql
{namespace="taskflow-obs-logs"}
```

```bash
loki_query '{namespace="taskflow-obs-logs"}' > loki-base.json
python3 - <<'PY'
import json
with open("loki-base.json", encoding="utf-8") as f:
    payload = json.load(f)
assert payload["status"] == "success"
assert payload["data"]["resultType"] == "streams"
entradas = sum(len(s["values"]) for s in payload["data"]["result"])
assert entradas > 0
print(f"Entradas reales: {entradas}")
PY
```

En la primera ejecución puede no haber datos todavía. En vez de repetir manualmente una
única consulta, usá polling durante 120–180 segundos. La respuesta ejecutable implementa
ese polling y vuelve a calcular `start`/`end` en cada intento.

---

## 4. `| json` y filtro de errores

```logql
{namespace="taskflow-obs-logs"} | json | __error__="" | level="ERROR"
```

| Etapa | Función |
|---|---|
| `{namespace="taskflow-obs-logs"}` | Selecciona streams por una label indexada |
| `\| json` | Extrae campos del contenido JSON de cada línea |
| `__error__=""` | Conserva líneas sin error de parsing; descarta el ruido no JSON |
| `level="ERROR"` | Filtra por el campo extraído, no por una label de stream |

La versión mínima pedida también es válida:

```logql
{namespace="taskflow-obs-logs"} | json | level="ERROR"
```

El ruido queda fuera porque no tiene un campo `level`, pero conviene hacer explícito
`__error__=""` cuando se quiere separar con claridad parsing exitoso de parsing fallido.
Para inspeccionar el problema, en cambio:

```logql
{namespace="taskflow-obs-logs"} | json | __error__="JSONParserErr"
```

**No uses `{level="ERROR"}`**: el Deployment no define esa label. `level` nace dentro
del JSON y sólo está disponible después del parser.

---

## 5. Filtros por `path` y `status`

```logql
{namespace="taskflow-obs-logs"}
  | json
  | __error__=""
  | path="/api/tasks"
  | status="500"
```

En una sola línea para la API:

```bash
loki_query '{namespace="taskflow-obs-logs"} | json | __error__="" | path="/api/tasks" | status="500"' \
  > loki-path-status.json
```

El generador produce periódicamente ese evento exacto, por lo que el polling debe hallar
entradas. Otros ejemplos:

```logql
{namespace="taskflow-obs-logs"} | json | __error__="" | path="/api/orders"
{namespace="taskflow-obs-logs"} | json | __error__="" | status="503"
{namespace="taskflow-obs-logs"} | json | __error__="" | event="request_failed"
```

Los filtros se evalúan de izquierda a derecha. Filtrar temprano reduce las líneas que
recorren las etapas siguientes, aunque no convierte los campos parseados en índices.

---

## 6. Métrica de logs: `rate` + `sum by(level)`

```logql
sum by (level) (
  rate({namespace="taskflow-obs-logs"} | json | __error__="" [1m])
)
```

También se acepta la forma compacta:

```logql
sum by(level)(rate({namespace="taskflow-obs-logs"} | json [1m]))
```

La primera variante excluye el ruido y agrupa sólo eventos correctamente parseados.
`rate` transforma líneas por segundo; `sum by(level)` suma streams conservando el campo
extraído `level` como etiqueta del resultado métrico. El `resultType` de `query_range`
para esta consulta es **`matrix`**, no `streams`.

Validación mínima de la respuesta:

1. `payload.status == "success"`.
2. `payload.data.resultType == "matrix"`.
3. Cada serie usada tiene `values`.
4. El segundo elemento de una muestra se convierte con `float(...)`.
5. Es finito y, para esta app periódica, al menos una tasa es positiva.

Los valores exactos cambian por alineación de ventanas y llegada del colector. No se debe
aprobar por la presencia del texto `"values"` ni exigir un decimal rígido.

---

## 7. Stream labels versus campos parseados

| Concepto | Dónde vive | Indexado | Ejemplo del lab |
|---|---|---|---|
| Stream label | Metadatos asociados por el colector | Sí | `namespace="taskflow-obs-logs"` |
| Campo JSON | Contenido de cada línea | No | `level`, `path`, `status`, `latency`, `event` |
| Label de resultado métrico | Resultado temporal de una agregación LogQL | No crea un stream nuevo | `sum by(level)(rate(...))` |

Las labels disponibles además de `namespace` dependen del colector; no hay que inventar
`level`, `pod` o `app` si no fueron comprobadas. El selector `{...}` usa el índice y es
la primera barrera. Los filtros sobre campos JSON requieren leer y parsear los chunks
seleccionados.

---

## 8. Regex cruda, `line_format` y `unwrap`

### `|~`: regex sobre la línea cruda

```logql
{namespace="taskflow-obs-logs"} |~ '"level": "ERROR"'
{namespace="taskflow-obs-logs"} |~ "ERROR"
```

La primera aprovecha el formato JSON emitido. La segunda también puede encontrar la línea
de ruido que contiene la palabra `ERROR`: **regex de texto no equivale a filtrar el campo
estructurado**. Los operadores `!=` y `!~` permiten exclusiones.

### `line_format`: cambia la presentación

```logql
{namespace="taskflow-obs-logs"}
  | json
  | __error__=""
  | line_format "{{.level}} path={{.path}} status={{.status}} latency={{.latency}}s event={{.event}}"
```

`line_format` reemplaza el texto mostrado usando una plantilla Go. No cambia las stream
labels originales ni vuelve indexables sus campos.

### `unwrap`: convierte un campo numérico en muestras (opcional)

```logql
quantile_over_time(
  0.95,
  {namespace="taskflow-obs-logs"}
    | json
    | __error__=""
    | unwrap latency [1m]
)
```

`unwrap latency` permite funciones sobre valores numéricos, por ejemplo
`avg_over_time`, `max_over_time` o `quantile_over_time`. Si el campo falta o no es un
número, aparece un error de muestra; por eso importan parsing y tipos consistentes.

---

## 9. Cardinalidad

`level` tiene pocos valores (`INFO`, `WARN`, `ERROR`) y es razonable para agrupar esta
métrica. Eso **no** significa que sea buena idea convertirlo en una stream label en el
colector. Mucho menos deben promoverse `request_id`, `user_id`, URLs con IDs o latencias:

- cada combinación de stream labels crea streams y aumenta índice, memoria y compacidad;
- los campos parseados no crean streams por sí solos, pero una agregación con labels de
  cardinalidad ilimitada puede crear una enorme cantidad de series temporales;
- conviene conservar paths y estados acotados, normalizar rutas y dejar identificadores
  únicos como campos buscables, no como labels.

---

## 10. Ejecutar todas las respuestas y checks

Desde la raíz del repositorio:

```bash
bash soluciones/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.answers.sh
```

La respuesta:

- aplica sólo el manifiesto propio y espera readiness;
- crea/recrea únicamente el helper `taskflow-loki-client`;
- hace polling de las cuatro consultas `query_range`;
- valida cantidades enteras para logs y decimales finitos/positivos para la métrica;
- no presupone una label de stream `level`.

---

## 11. Errores comunes

| Problema | Causa probable | Acción |
|---|---|---|
| Resultado base vacío | El colector aún no envió logs o usa otra label | Esperar con polling e inspeccionar las labels reales |
| `level=ERROR` vacío | Se usó como stream label o falta `\| json` | Seleccionar por namespace y parsear antes de filtrar |
| Aparece ruido | Sólo se aplicó `\| json` | Añadir `__error__=""` o inspeccionar `JSONParserErr` |
| Métrica vacía | Ventana demasiado corta, ingestión atrasada o parser inválido | Probar base, luego errores, finalmente `rate[1m]` |
| Se esperaba `streams` | La consulta es métrica | Para `rate`/`sum`, validar `resultType=matrix` |
| `unwrap` falla | `latency` ausente/no numérico o ruido no JSON | Filtrar errores de parsing y mantener tipo numérico |

---

## 12. Limpieza

```bash
bash cleanup/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.cleanup.sh
```

El cleanup es idempotente y borra únicamente `taskflow-obs-logs` (incluidos app y helper)
y `/tmp/lab-observabilidad-loki`. No consulta APIs destructivas ni toca Loki, `monitoring`,
otros namespaces o laboratorios.
