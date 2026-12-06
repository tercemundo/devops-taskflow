# Solución — `07_lab_opentelemetry_trazas_y_tempo.sh`

**Script generador:** `scripts/11_observabilidad/07_lab_opentelemetry_trazas_y_tempo.sh`  
**Escenario creado en:** `/tmp/lab-observabilidad-tracing`  
**Namespace propio:** `taskflow-obs-tracing`  
**Tema:** instrumentación con OpenTelemetry SDK, exportación OTLP HTTP/protobuf directa a Tempo y consulta desde Grafana.

## 1. Requisitos y puertos del stack compartido

Se necesita `kubectl`, un clúster accesible y el stack compartido ya instalado en
`monitoring`. El escenario está validado para el chart `grafana/tempo` **1.24.4** con
**Tempo 2.9.0**.

| Servicio existente | Puerto | Uso en este lab |
|---|---:|---|
| `tempo.monitoring.svc` | `3200` | API HTTP de Tempo: `/ready`, `/api/traces/<id>` |
| `tempo.monitoring.svc` | `4318` | Ingesta OTLP HTTP/protobuf, path `/v1/traces` |
| `monitoring-grafana.monitoring.svc` | `80` | UI/API de Grafana |

El Deployment de Grafana debe tener habilitado el **sidecar de datasources** que
selecciona ConfigMaps con `grafana_datasource=1`. No se crea ningún Service adicional
para Tempo ni se modifica el stack compartido.

Comprobaciones previas:

```bash
kubectl cluster-info
kubectl -n monitoring get svc tempo monitoring-grafana
kubectl -n monitoring get svc tempo -o jsonpath='{.spec.ports[*].port}{"\n"}'
# Deben figurar 3200 y 4318.
kubectl get --raw='/api/v1/namespaces/monitoring/services/http:tempo:3200/proxy/ready'
# Respuesta esperada: ready
```

---

## 2. Generar el escenario

```bash
bash scripts/11_observabilidad/07_lab_opentelemetry_trazas_y_tempo.sh
cd /tmp/lab-observabilidad-tracing
ls
# grafana-tempo-datasource.yaml  query_tempo.py  tempo-client.yaml  tracing-app.yaml
```

El generador sólo escribe en su directorio fijo de `/tmp`; no aplica recursos al clúster.

| Archivo | Contenido |
|---|---|
| `tracing-app.yaml` | Namespace propio, ConfigMap con `app.py` y Deployment generador de trazas |
| `tempo-client.yaml` | Pod helper temporal con Python stdlib para consultar Tempo |
| `query_tempo.py` | GET por Trace ID y validación de Resource, spans, atributos y eventos |
| `grafana-tempo-datasource.yaml` | ConfigMap propio detectable por el sidecar de Grafana |

---

## 3. Aplicar la app instrumentada y esperar Ready

```bash
kubectl apply -f tracing-app.yaml
kubectl -n taskflow-obs-tracing rollout status deployment/taskflow-obs07 --timeout=420s
kubectl -n taskflow-obs-tracing wait \
  --for=condition=Ready pod -l app=taskflow-obs07 --timeout=120s
kubectl -n taskflow-obs-tracing get deploy,pods -o wide
```

Al arrancar, el contenedor instala versiones pineadas:

```text
opentelemetry-sdk==1.29.0
opentelemetry-exporter-otlp-proto-http==1.29.0
```

La `startupProbe` tolera hasta cinco minutos de descarga e instalación. La app crea
`/tmp/taskflow-obs07.ready` únicamente después de inicializar SDK y exporter; esa marca
también controla readiness. Si el contenedor se reinicia, vuelve a ejecutar todo el
proceso porque la marca pertenece a su filesystem descartable.

El exporter recibe esta configuración:

```yaml
OTEL_EXPORTER_OTLP_TRACES_ENDPOINT: http://tempo.monitoring.svc:4318/v1/traces
OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf
```

No hay OpenTelemetry Collector: el SDK exporta **directamente** a Tempo. El puerto de
ingesta no es el mismo que el puerto de consulta.

### Trazas generadas

Cada cinco segundos se crea una traza con `service.name=taskflow-obs07` y tres spans:

| Span | Rol | Atributos/eventos destacados |
|---|---|---|
| `taskflow.pedido.procesar` | Raíz | `taskflow.business.flow=checkout`, `taskflow.order.id`; eventos `pedido.recibido` y `pedido.confirmado` |
| `taskflow.inventario.reservar` | Hijo | SKU, unidades y evento `inventario.reservado` |
| `taskflow.pedido.persistir` | Hijo | Sistema simulado y evento `pedido.persistido` |

`taskflow.order.id` cambia en cada iteración; el atributo de negocio
`taskflow.business.flow` permite reconocer el flujo sin depender del nombre del Pod.

---

## 4. Capturar un `trace_id` desde los logs

La aplicación escribe un log JSON después de cerrar el span raíz y hacer `force_flush`.
El identificador se formatea como **32 caracteres hexadecimales**, sin prefijo `0x`.
No contiene credenciales.

```bash
APP_POD="$(kubectl -n taskflow-obs-tracing get pods \
  -l app=taskflow-obs07 --field-selector=status.phase=Running \
  -o jsonpath='{.items[0].metadata.name}')"
kubectl -n taskflow-obs-tracing logs "$APP_POD" --tail=30
```

Ejemplo de forma (los valores reales varían):

```json
{"level":"INFO","msg":"traza_exportada","service.name":"taskflow-obs07","trace_id":"0123456789abcdef0123456789abcdef","order_id":"order-1730000000000000000","expected_spans":3}
```

Captura repetible sin `jq`:

```bash
TRACE_ID=""
ORDER_ID=""
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  TRACE_LINE="$(kubectl -n taskflow-obs-tracing logs "$APP_POD" --tail=200 \
    | grep -F '"msg":"traza_exportada"' | tail -n 1 || true)"
  if [[ "$TRACE_LINE" =~ \"trace_id\":\"([0-9a-f]{32})\" ]]; then
    candidate_trace="${BASH_REMATCH[1]}"
    if [[ "$TRACE_LINE" =~ \"order_id\":\"(order-[0-9]+)\" ]]; then
      TRACE_ID="$candidate_trace"
      ORDER_ID="${BASH_REMATCH[1]}"
      break
    fi
  fi
  sleep 2
done
[[ -n "$TRACE_ID" && -n "$ORDER_ID" ]]
printf 'trace_id=%s\norder_id=%s\n' "$TRACE_ID" "$ORDER_ID"
```

El `trace_id` no es un secreto: es una correlación temporal del ejercicio. Aun así, en
sistemas reales conviene controlar cardinalidad, retención y datos sensibles en atributos
y logs.

---

## 5. Consultar Tempo por Trace ID con polling

El helper usa sólo `urllib` y `json` de la stdlib; no instala paquetes ni necesita `curl`,
`jq` ni credenciales.

```bash
kubectl apply -f tempo-client.yaml
kubectl -n taskflow-obs-tracing wait \
  --for=condition=Ready pod/taskflow-obs07-client --timeout=180s
```

La consulta equivalente que ejecuta el helper es:

```text
GET http://tempo.monitoring.svc:3200/api/traces/<trace_id>
```

Una respuesta HTTP exitosa no basta: Tempo puede devolver inicialmente una traza
incompleta mientras termina la ingesta. Este polling considera éxito sólo cuando están
todos los datos esperados:

```bash
TRACE_QUERY_OK=0
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  if QUERY_OUTPUT="$(kubectl -n taskflow-obs-tracing exec -i taskflow-obs07-client -- \
    python3 - "$TRACE_ID" "$ORDER_ID" < query_tempo.py)"; then
    TRACE_QUERY_OK=1
    break
  fi
  sleep 3
done
[[ "$TRACE_QUERY_OK" == "1" ]]
printf '%s\n' "$QUERY_OUTPUT"
```

Salida esperada:

```text
service.name=taskflow-obs07
span_count=3
taskflow.business.flow=checkout
taskflow.order.id=order-<valor-del-log>
event_count=4
trace_id=<el-mismo-id-de-32-hex>
```

`query_tempo.py` valida explícitamente:

1. `service.name=taskflow-obs07` en los **atributos del Resource**.
2. Exactamente tres spans y sus tres names esperados.
3. Un único span raíz con `taskflow.business.flow=checkout`.
4. Coincidencia de `taskflow.order.id` con el log capturado.
5. Los cuatro eventos de negocio.
6. Compatibilidad con `scopeSpans` y el nombre anterior
   `instrumentationLibrarySpans` del JSON OTLP.

Se consulta `/api/traces/<id>` porque, conociendo el ID, es determinista y no depende de
índices, ventanas de tiempo ni variantes de `/api/search` entre versiones de Tempo.

Cuando termines las consultas manuales, el helper se puede borrar sin tocar la app:

```bash
kubectl -n taskflow-obs-tracing delete pod taskflow-obs07-client --ignore-not-found
```

---

## 6. ConfigMap de datasource Tempo para Grafana

Aplicá el objeto propio:

```bash
kubectl apply -f grafana-tempo-datasource.yaml
kubectl -n monitoring get configmap grafana-datasource-taskflow-obs07-tempo --show-labels
```

Puntos esenciales:

```yaml
metadata:
  name: grafana-datasource-taskflow-obs07-tempo
  namespace: monitoring
  labels:
    grafana_datasource: "1"
    app.kubernetes.io/part-of: taskflow-obs07
# Dentro del datasource:
# uid: taskflow-obs07-tempo
# type: tempo
# url: http://tempo.monitoring.svc:3200
```

Verificación segura del contenido esperado, sin volcar el ConfigMap ni leer credenciales
de Grafana:

```bash
DS_DATA="$(kubectl -n monitoring get configmap grafana-datasource-taskflow-obs07-tempo \
  -o jsonpath='{.data.taskflow-obs07-tempo\.yaml}')"
grep -Eq '^[[:space:]]*uid:[[:space:]]*taskflow-obs07-tempo[[:space:]]*$' <<<"$DS_DATA"
grep -Eq '^[[:space:]]*type:[[:space:]]*tempo[[:space:]]*$' <<<"$DS_DATA"
grep -Eq '^[[:space:]]*url:[[:space:]]*http://tempo\.monitoring\.svc:3200[[:space:]]*$' <<<"$DS_DATA"
! grep -Eiq '^[[:space:]]*(password|secureJsonData|basicAuth|token|authorization):' <<<"$DS_DATA"
unset DS_DATA
```

Estas comprobaciones validan la entrada que consume el sidecar. No imprimen usuarios,
contraseñas, tokens ni el Secret administrativo de Grafana. El sidecar puede tardar unos
segundos en detectar el ConfigMap y provisionar el datasource; **no reinicies Grafana**.

En Grafana, ingresá con el método administrado por tu clúster y abrí **Explore →
TaskFlow Tempo OBS07**. Elegí consulta por **Trace ID**, pegá el valor capturado y
comprobá la cascada raíz/hijos, duraciones, Resource attributes y eventos.

---

## 7. Conceptos: traza, span y propagación de contexto

### Traza

Una **traza** representa el recorrido completo de una operación. Todos sus spans tienen
el mismo `trace_id`. En este ejercicio, procesar un pedido es una traza; reservar
inventario y persistirlo forman parte de esa misma operación.

### Span

Un **span** mide una unidad de trabajo con nombre, inicio, fin/duración, `span_id`,
referencia al padre, estado, atributos y eventos puntuales. La relación padre/hijo permite
entender causalidad y no sólo tiempos aislados. Los atributos del Resource, como
`service.name`, describen quién produjo la telemetría; los atributos del span describen la
operación.

### Propagación de contexto

El **contexto** incluye, como mínimo, `trace_id`, `span_id` y flags como `sampled`. Al
entrar en un `start_as_current_span`, el SDK activa el contexto; los spans hijos toman el
span activo como padre automáticamente.

Entre procesos, el contexto suele viajar en headers como W3C `traceparent`: el cliente lo
inyecta y el servidor lo extrae para continuar la misma traza. Este lab tiene tres spans
**dentro de un mismo proceso**, por lo que demuestra parentesco y contexto local, no un
salto HTTP entre microservicios. OTLP transporta los spans resultantes a Tempo; no debe
confundirse ese transporte con la propagación de contexto entre servicios.

---

## 8. OTLP, exportación y muestreo

**OTLP (OpenTelemetry Protocol)** es el protocolo estándar para enviar trazas, métricas y
logs. Acá se usa su variante **HTTP con payload protobuf** a `tempo:4318/v1/traces`.
Después, la consulta `/api/traces/<id>` va al servidor HTTP de Tempo en `3200` y devuelve
una representación JSON de los datos OTLP.

El lab usa `SimpleSpanProcessor`: cada span se exporta sincrónicamente al finalizar. Es
simple y útil para aprender, pero puede agregar latencia y presión al backend. En
producción suele usarse `BatchSpanProcessor` para agrupar envíos, con límites de cola y
timeouts apropiados. `force_flush` ayuda a que el ejercicio no dependa de un batch
pendiente al terminar cada iteración.

El `TracerProvider` fija `ALWAYS_ON`: se muestrea el **100 %**, adecuado para que cada
traza del lab sea recuperable. En producción:

- *Head sampling*: el SDK decide al inicio; por ejemplo, `TraceIdRatioBased` conserva una
  fracción y reduce costo, pero puede descartar justo una traza interesante.
- *ParentBased*: respeta la decisión del padre para evitar cortar trazas distribuidas.
- *Tail sampling*: un collector/backend con buffers decide después de observar la traza;
  permite priorizar errores o latencia, a costa de más memoria y complejidad. No se
  despliega un Collector en este ejercicio.

---

## 9. Diferencia con métricas y logs

| Señal | Pregunta que responde | Ejemplo |
|---|---|---|
| Métrica | ¿Cuánto, con qué frecuencia o qué distribución en una ventana? | RPS, porcentaje de errores, histograma p95 |
| Log | ¿Qué ocurrió en un evento discreto y qué contexto textual tenía? | `traza_exportada` con `trace_id` y `order_id` |
| Traza | ¿Por dónde pasó una operación, en qué orden y dónde consumió tiempo? | Raíz de pedido con hijos de inventario y persistencia |

Las métricas agregan y suelen ser baratas para alertar; los logs conservan detalle
discreto; las trazas muestran estructura causal y latencia por operación. Son
complementarias. Un log con `trace_id` permite saltar a una traza; una métrica puede
alertar sobre latencia y una traza ejemplar ayuda a localizar el span responsable.
Guardar cada request como log no sustituye una traza, y una traza no reemplaza series
agregadas de largo plazo.

---

## 10. Respuesta ejecutable

```bash
bash soluciones/11_observabilidad/07_lab_opentelemetry_trazas_y_tempo.answers.sh
```

La respuesta:

- valida los puertos compartidos y `/ready` de Tempo antes de aplicar;
- aplica la app y espera rollout/readiness;
- captura con polling un ID hexadecimal y su pedido;
- crea sólo el helper propio y consulta Tempo `3200` hasta obtener la traza completa;
- verifica Resource, tres spans, atributo de negocio, pedido y eventos;
- aplica y valida el ConfigMap propio sin mostrar credenciales;
- elimina el helper al salir y deja app/datasource para explorar en Grafana.

No ejecuta la limpieza del namespace ni del datasource al terminar.

### Errores comunes

| Problema | Causa probable | Revisión |
|---|---|---|
| `tempo ... debe exponer API 3200` | Service o stack distinto del requerido | `kubectl -n monitoring get svc tempo -o yaml` y puertos del chart |
| El Pod tarda en arrancar | Pull de imagen o instalación pineada de dependencias | `describe pod`, logs y espera de `startupProbe` |
| `CrashLoopBackOff` en `pip install` | Red/DNS del clúster o acceso al índice de paquetes | Eventos y logs del contenedor; no cambies el endpoint OTLP |
| No hay logs `traza_exportada` | App no Ready, reinicios o timeout de flush | `get pods`, logs recientes y conectividad a `tempo:4318` |
| `HTTP 404` al consultar | Ingesta aún incompleta, ID incorrecto o retención vencida | Mantener polling, capturar un ID reciente y revisar Tempo |
| Traza con menos de tres spans | Consulta demasiado temprana o errores de exportación | Continuar polling y revisar logs del SDK/app |
| `service.name` ausente | Se consultó otra traza o cambió el Resource | Usar el ID del log y confirmar `taskflow-obs07` |
| Grafana no muestra el datasource | Sidecar deshabilitado, label incorrecta o recarga pendiente | Confirmar `grafana_datasource=1` y logs del sidecar, sin reiniciar Grafana |
| El helper no consulta Tempo | DNS/NetworkPolicy o puerto incorrecto | Probar `/ready` en el Service `tempo:3200` y revisar políticas |

---

## 11. Limpieza

```bash
bash cleanup/11_observabilidad/07_lab_opentelemetry_trazas_y_tempo.cleanup.sh
```

El cleanup tiene rutas y nombres fijos, comprueba labels de propiedad y es idempotente.
Elimina únicamente:

1. el helper propio, si quedó activo;
2. `taskflow-obs-tracing` y su contenido;
3. `monitoring/grafana-datasource-taskflow-obs07-tempo`;
4. `/tmp/lab-observabilidad-tracing`.

Si un objeto existe con labels de propiedad inesperados, lo preserva y devuelve error.
**Nunca** borra ni reinicia los Deployments/Services compartidos de Tempo o Grafana, ni
otros ConfigMaps de datasources.
