MÓDULO 09 · OBSERVABILIDAD

OpenTelemetry SDK, OTLP HTTP/protobuf,
Tempo y Grafana
Desafío · 07_lab_opentelemetry_trazas_y_tempo

Objetivo
Resolver el ejercicio OpenTelemetry SDK, OTLP HTTP/protobuf, Tempo y Grafana del módulo
09. El script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-observabilidad-tracing

Namespace

taskflow-obs-tracing

Imágenes

python:3.12-slim

Consigna
1. Verifica tempo.monitoring.svc (3200 y 4318) y monitoring-grafana:80.
2. Aplica tracing-app.yaml y espera taskflow-obs07 Ready; la app genera 3 spans por traza.
3. Captura trace_id y order_id de un log traza_exportada.
4. Aplica tempo-client.yaml y consulta con polling GET /api/traces/<id> en Tempo:3200 mediante
query_tempo.py; valida service.name, 3 spans, atributos y eventos.
5. Aplica grafana-tempo-datasource.yaml; el sidecar usa grafana_datasource=1.
6. Explora la traza por Trace ID en el datasource TaskFlow Tempo OBS07. Respuesta:
09/soluciones/07_lab_opentelemetry_trazas_y_tempo.answers.sh Limpieza:
09/cleanup/07_lab_opentelemetry_trazas_y_tempo.cleanup.sh NO borres Tempo, Grafana ni otros
recursos compartidos de monitoring.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Requisitos y puertos del stack compartido
Se necesita kubectl , un clúster accesible y el stack compartido ya instalado en monitoring . El
escenario está validado para el chart grafana/tempo 1.24.4 con Tempo 2.9.0.
Servicio existentePuertoUso en este lab tempo.monitoring.svc 3200 API HTTP de Tempo: /ready ,
/api/traces/<id> tempo.monitoring.svc 4318 Ingesta OTLP HTTP/protobuf, path /v1/traces
monitoring-grafana.monitoring.svc 80 UI/API de Grafana
El Deployment de Grafana debe tener habilitado el sidecar de datasources que selecciona
ConfigMaps con grafana_datasource=1 . No se crea ningún Service adicional para Tempo ni se
modifica el stack compartido.
Comprobaciones previas:
kubectl cluster-info
kubectl -n monitoring get svc tempo monitoring-grafana
kubectl -n monitoring get svc tempo -o jsonpath='{.spec.ports[*].port}{"\n"}'
# Deben figurar 3200 y 4318.
kubectl get --raw='/api/v1/namespaces/monitoring/services/http:tempo:3200/proxy/ready'
# Respuesta esperada: ready

Aplicar la app instrumentada y esperar Ready
kubectl apply -f tracing-app.yaml
kubectl -n taskflow-obs-tracing rollout status deployment/taskflow-obs07 --timeout=420s
kubectl -n taskflow-obs-tracing wait \
--for=condition=Ready pod -l app=taskflow-obs07 --timeout=120s
kubectl -n taskflow-obs-tracing get deploy,pods -o wide

Al arrancar, el contenedor instala versiones pineadas:
opentelemetry-sdk==1.29.0
opentelemetry-exporter-otlp-proto-http==1.29.0

La startupProbe tolera hasta cinco minutos de descarga e instalación. La app crea /tmp/taskflowobs07.ready únicamente después de inicializar SDK y exporter; esa marca también controla
readiness. Si el contenedor se reinicia, vuelve a ejecutar todo el proceso porque la marca
pertenece a su filesystem descartable.
El exporter recibe esta configuración:
OTEL_EXPORTER_OTLP_TRACES_ENDPOINT: http://tempo.monitoring.svc:4318/v1/traces
OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf

No hay OpenTelemetry Collector: el SDK exporta directamente a Tempo. El puerto de ingesta no
es el mismo que el puerto de consulta.
### Trazas generadas
Cada cinco segundos se crea una traza con service.name=taskflow-obs07 y tres spans:
SpanRolAtributos/eventos destacados
taskflow.pedido.procesar Raíz taskflow.business.flow=checkout , taskflow.order.id ; eventos

pedido.recibido y pedido.confirmado taskflow.inventario.reservar HijoSKU, unidades y evento
inventario.reservado taskflow.pedido.persistir HijoSistema simulado y evento
pedido.persistido
taskflow.order.id cambia en cada iteración; el atributo de negocio taskflow.business.flow

permite reconocer el flujo sin depender del nombre del Pod.

Capturar un `trace_id` desde los logs
La aplicación escribe un log JSON después de cerrar el span raíz y hacer force_flush . El
identificador se formatea como 32 caracteres hexadecimales, sin prefijo 0x . No contiene
credenciales.
APP_POD="$(kubectl -n taskflow-obs-tracing get pods \
-l app=taskflow-obs07 --field-selector=status.phase=Running \
-o jsonpath='{.items[0].metadata.name}')"
kubectl -n taskflow-obs-tracing logs "$APP_POD" --tail=30

Ejemplo de forma (los valores reales varían):
{"level":"INFO","msg":"traza_exportada","service.name":"taskflowobs07","trace_id":"0123456789abcdef0123456789abcdef","order_id":"order1730000000000000000","expected_spans":3}

Captura repetible sin jq :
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

El trace_id no es un secreto: es una correlación temporal del ejercicio. Aun así, en sistemas reales
conviene controlar cardinalidad, retención y datos sensibles en atributos y logs.

Consultar Tempo por Trace ID con polling
El helper usa sólo urllib y json de la stdlib; no instala paquetes ni necesita curl , jq ni
credenciales.
kubectl apply -f tempo-client.yaml
kubectl -n taskflow-obs-tracing wait \
--for=condition=Ready pod/taskflow-obs07-client --timeout=180s

La consulta equivalente que ejecuta el helper es:

GET http://tempo.monitoring.svc:3200/api/traces/<trace_id>

Una respuesta HTTP exitosa no basta: Tempo puede devolver inicialmente una traza incompleta
mientras termina la ingesta. Este polling considera éxito sólo cuando están todos los datos
esperados:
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

Salida esperada:
service.name=taskflow-obs07
span_count=3
taskflow.business.flow=checkout
taskflow.order.id=order-<valor-del-log>
event_count=4
trace_id=<el-mismo-id-de-32-hex>

query_tempo.py valida explícitamente:

1. service.name=taskflow-obs07 en los atributos del Resource. 2. Exactamente tres spans y sus
tres names esperados. 3. Un único span raíz con taskflow.business.flow=checkout . 4. Coincidencia
de taskflow.order.id con el log capturado. 5. Los cuatro eventos de negocio. 6. Compatibilidad
con scopeSpans y el nombre anterior instrumentationLibrarySpans del JSON OTLP.
Se consulta /api/traces/<id> porque, conociendo el ID, es determinista y no depende de índices,
ventanas de tiempo ni variantes de /api/search entre versiones de Tempo.
Cuando termines las consultas manuales, el helper se puede borrar sin tocar la app:
kubectl -n taskflow-obs-tracing delete pod taskflow-obs07-client --ignore-not-found

ConfigMap de datasource Tempo para Grafana
Aplicá el objeto propio:
kubectl apply -f grafana-tempo-datasource.yaml
kubectl -n monitoring get configmap grafana-datasource-taskflow-obs07-tempo --show-labels

Puntos esenciales:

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

Verificación segura del contenido esperado, sin volcar el ConfigMap ni leer credenciales de
Grafana:
DS_DATA="$(kubectl -n monitoring get configmap grafana-datasource-taskflow-obs07-tempo \
-o jsonpath='{.data.taskflow-obs07-tempo\.yaml}')"
grep -Eq '^[[:space:]]*uid:[[:space:]]*taskflow-obs07-tempo[[:space:]]*$' <<<"$DS_DATA"
grep -Eq '^[[:space:]]*type:[[:space:]]*tempo[[:space:]]*$' <<<"$DS_DATA"
grep -Eq '^[[:space:]]*url:[[:space:]]*http://tempo\.monitoring\.svc:3200[[:space:]]*$'
<<<"$DS_DATA"
! grep -Eiq '^[[:space:]]*(password|secureJsonData|basicAuth|token|authorization):' <<<"$DS_DATA"
unset DS_DATA

Estas comprobaciones validan la entrada que consume el sidecar. No imprimen usuarios,
contraseñas, tokens ni el Secret administrativo de Grafana. El sidecar puede tardar unos segundos
en detectar el ConfigMap y provisionar el datasource; no reinicies Grafana.
En Grafana, ingresá con el método administrado por tu clúster y abrí **Explore → TaskFlow Tempo
OBS07. Elegí consulta por Trace ID**, pegá el valor capturado y comprobá la cascada raíz/hijos,
duraciones, Resource attributes y eventos.

Conceptos: traza, span y propagación de contexto
### Traza
Una traza representa el recorrido completo de una operación. Todos sus spans tienen el mismo
trace_id . En este ejercicio, procesar un pedido es una traza; reservar inventario y persistirlo
forman parte de esa misma operación.
### Span
Un span mide una unidad de trabajo con nombre, inicio, fin/duración, span_id , referencia al
padre, estado, atributos y eventos puntuales. La relación padre/hijo permite entender causalidad y
no sólo tiempos aislados. Los atributos del Resource, como service.name , describen quién produjo
la telemetría; los atributos del span describen la operación.
### Propagación de contexto
El contexto incluye, como mínimo, trace_id , span_id y flags como sampled . Al entrar en un
start_as_current_span , el SDK activa el contexto; los spans hijos toman el span activo como padre
automáticamente.
Entre procesos, el contexto suele viajar en headers como W3C traceparent : el cliente lo inyecta y
el servidor lo extrae para continuar la misma traza. Este lab tiene tres spans dentro de un
mismo proceso, por lo que demuestra parentesco y contexto local, no un salto HTTP entre
microservicios. OTLP transporta los spans resultantes a Tempo; no debe confundirse ese transporte
con la propagación de contexto entre servicios.

OTLP, exportación y muestreo
OTLP (OpenTelemetry Protocol) es el protocolo estándar para enviar trazas, métricas y logs.
Acá se usa su variante HTTP con payload protobuf a tempo:4318/v1/traces . Después, la
consulta /api/traces/<id> va al servidor HTTP de Tempo en 3200 y devuelve una representación
JSON de los datos OTLP.
El lab usa SimpleSpanProcessor : cada span se exporta sincrónicamente al finalizar. Es simple y útil
para aprender, pero puede agregar latencia y presión al backend. En producción suele usarse
BatchSpanProcessor para agrupar envíos, con límites de cola y timeouts apropiados. force_flush
ayuda a que el ejercicio no dependa de un batch pendiente al terminar cada iteración.
El TracerProvider fija ALWAYS_ON : se muestrea el 100 %, adecuado para que cada traza del lab sea
recuperable. En producción:

Head sampling: el SDK decide al inicio; por ejemplo, TraceIdRatioBased conserva una
fracción y reduce costo, pero puede descartar justo una traza interesante.

ParentBased: respeta la decisión del padre para evitar cortar trazas distribuidas.
Tail sampling: un collector/backend con buffers decide después de observar la traza;
permite priorizar errores o latencia, a costa de más memoria y complejidad. No se despliega un
Collector en este ejercicio.

Diferencia con métricas y logs
SeñalPregunta que respondeEjemplo Métrica¿Cuánto, con qué frecuencia o qué distribución en una
ventana?RPS, porcentaje de errores, histograma p95 Log¿Qué ocurrió en un evento discreto y qué
contexto textual tenía? traza_exportada con trace_id y order_id Traza¿Por dónde pasó una
operación, en qué orden y dónde consumió tiempo?Raíz de pedido con hijos de inventario y
persistencia
Las métricas agregan y suelen ser baratas para alertar; los logs conservan detalle discreto; las
trazas muestran estructura causal y latencia por operación. Son complementarias. Un log con
trace_id permite saltar a una traza; una métrica puede alertar sobre latencia y una traza ejemplar
ayuda a localizar el span responsable. Guardar cada request como log no sustituye una traza, y
una traza no reemplaza series agregadas de largo plazo.

Respuesta ejecutable
bash 09/soluciones/07_lab_opentelemetry_trazas_y_tempo.answers.sh

La respuesta:
valida los puertos compartidos y /ready de Tempo antes de aplicar;
aplica la app y espera rollout/readiness;
captura con polling un ID hexadecimal y su pedido;
crea sólo el helper propio y consulta Tempo 3200 hasta obtener la traza completa;
verifica Resource, tres spans, atributo de negocio, pedido y eventos;
aplica y valida el ConfigMap propio sin mostrar credenciales;
elimina el helper al salir y deja app/datasource para explorar en Grafana.
No ejecuta la limpieza del namespace ni del datasource al terminar.

### Errores comunes
ProblemaCausa probableRevisión tempo ... debe exponer API 3200 Service o stack distinto del
requerido kubectl -n monitoring get svc tempo -o yaml y puertos del chart El Pod tarda en
arrancarPull de imagen o instalación pineada de dependencias describe pod , logs y espera de
startupProbe CrashLoopBackOff en pip install Red/DNS del clúster o acceso al índice de
paquetesEventos y logs del contenedor; no cambies el endpoint OTLP No hay logs
traza_exportada App no Ready, reinicios o timeout de flush get pods , logs recientes y conectividad
a tempo:4318 HTTP 404 al consultarIngesta aún incompleta, ID incorrecto o retención
vencidaMantener polling, capturar un ID reciente y revisar Tempo Traza con menos de tres
spansConsulta demasiado temprana o errores de exportaciónContinuar polling y revisar logs del
SDK/app service.name ausenteSe consultó otra traza o cambió el ResourceUsar el ID del log y
confirmar taskflow-obs07 Grafana no muestra el datasourceSidecar deshabilitado, label incorrecta
o recarga pendienteConfirmar grafana_datasource=1 y logs del sidecar, sin reiniciar Grafana El
helper no consulta TempoDNS/NetworkPolicy o puerto incorrectoProbar /ready en el Service
tempo:3200 y revisar políticas

devops-taskflow · módulo 09 · 07_lab_opentelemetry_trazas_y_tempo

