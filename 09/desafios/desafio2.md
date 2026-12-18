MÓDULO 09 · OBSERVABILIDAD

02_lab_servicemonitor_y_descubrimiento
Desafío · 02_lab_servicemonitor_y_descubrimiento

Objetivo
Resolver el ejercicio 02_lab_servicemonitor_y_descubrimiento del módulo 09. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-observabilidad-scrape

Imágenes

busybox:1.36, python:3.12-alpine

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Requisitos
Se necesita kubectl , python3 para interpretar JSON y el Prometheus compartido:
kubectl cluster-info
kubectl get crd servicemonitors.monitoring.coreos.com
kubectl -n monitoring get svc monitoring-kube-prometheus-prometheus

Prometheus está disponible como monitoring-kube-prometheus-prometheus:9090 en monitoring . El
ServiceMonitor debe tener release: monitoring . El lab no modifica el Deployment, la
configuración ni los Secrets de Prometheus.

Generación local
bash 09/scripts/02_lab_servicemonitor_y_descubrimiento.sh
cd /tmp/lab-observabilidad-scrape
ls
# app.py app.yaml load-generator.yaml servicemonitor-scrape.yaml

El generador sólo escribe en /tmp/lab-observabilidad-scrape ; no ejecuta kubectl ni instala
paquetes. La aplicación python:3.12-alpine implementa el formato de exposición Prometheus con
la biblioteca estándar, sin pip .
Rutas:
RutaFunción /metrics Expone taskflow_scrape_requests_total como Counter /tasks HTTP 200 e
incrementa el Counter /healthz Readiness
El scrape de /metrics no incrementa el Counter: los cambios observados son atribuibles al tráfico
de /tasks .

Baseline: aplicación anotada, sin ServiceMonitor
Si existiera de una ejecución anterior, se elimina únicamente el ServiceMonitor propio antes de
medir la baseline:
kubectl -n monitoring delete servicemonitor taskflow-scrape-discovery \
--ignore-not-found=true --wait=true --timeout=90s
kubectl apply -f app.yaml
kubectl -n taskflow-obs-scrape rollout status deployment/taskflow-scrape-app --timeout=300s

El Pod tiene estas anotaciones:
prometheus.io/scrape: "true"
prometheus.io/port: "8000"
prometheus.io/path: "/metrics"

El Service ya tiene endpoints y la aplicación ya responde, pero todavía no se creó el objeto de
descubrimiento. Verificación directa sin port-forward:

kubectl get --raw \
/api/v1/namespaces/taskflow-obs-scrape/services/taskflow-scrape-svc:8000/proxy/metrics
kubectl -n taskflow-obs-scrape get endpoints taskflow-scrape-svc \
-o jsonpath='{.subsets[*].addresses[*].ip}{"\n"}'

Debe aparecer:
# HELP taskflow_scrape_requests_total Requests /tasks recibidas
# TYPE taskflow_scrape_requests_total counter
taskflow_scrape_requests_total{method="GET",path="/tasks",status="200"} 0

Consultar los targets activos en Prometheus mediante el API proxy:
kubectl get --raw \
'/api/v1/namespaces/monitoring/services/monitoring-kube-prometheusprometheus:9090/proxy/api/v1/targets?state=active' \
| python3 -m json.tool

No debe haber un target con ambas labels namespace="taskflow-obs-scrape" y job="taskflowscrape-svc" . La ausencia se espera con polling y timeout, porque una recarga anterior puede
tardar en reflejarse. Las anotaciones sólo serían suficientes si existiera otra configuración de
scrape que explícitamente las interpretara; ése no es el mecanismo que ejercita este lab.

Aplicar el ServiceMonitor
kubectl apply -f servicemonitor-scrape.yaml
kubectl -n monitoring get servicemonitor taskflow-scrape-discovery -o yaml

El manifiesto resume cuatro contratos distintos:
metadata:
namespace: monitoring
labels:
release: monitoring
spec:
namespaceSelector:
matchNames: [taskflow-obs-scrape]
selector:
matchLabels:
app: taskflow-scrape-app
scrape: enabled
endpoints:
- port: http
path: /metrics
interval: 15s

### 4.1 Selección del ServiceMonitor por Prometheus
release: monitoring es una label del objeto ServiceMonitor. El selector de Prometheus la usa

para decidir si carga esa configuración. No es la label que selecciona Pods ni una anotación
mágica del workload.
### 4.2 namespaceSelector
El objeto vive en monitoring , pero los Services están en taskflow-obs-scrape .
namespaceSelector.matchNames habilita ese namespace de forma explícita. Sin este campo, el
ServiceMonitor buscaría en su propio namespace y no encontraría el Service del lab.

### 4.3 Selección de Services y selección de Pods
spec.selector.matchLabels del ServiceMonitor selecciona Services, no Pods. Debe coincidir con

las labels de metadata del Service:
app: taskflow-scrape-app
scrape: enabled

En cambio, Service.spec.selector.app selecciona los Pods que forman los endpoints. Ambos
selectores intervienen en lugares diferentes. Cambiar una label del Service puede dejar endpoints
sanos pero eliminar el target de Prometheus.
### 4.4 Puerto y endpoints
ServiceMonitor.spec.endpoints[0].port: http referencia el nombre del puerto en
Service.spec.ports , no necesariamente el nombre containerPort . El Service publica port: 8000 ,
targetPort: http y name: http . Para descubrir un target deben existir endpoints; para que esté

saludable, el scrape HTTP debe funcionar.

Target activo, `up` y salud
Después de aplicar el ServiceMonitor, se repite la consulta /api/v1/targets?state=active hasta
encontrar el target propio con:
{
"labels": {
"namespace": "taskflow-obs-scrape",
"job": "taskflow-scrape-svc"
},
"health": "up"
}

La respuesta contiene además la URL de scrape, el último scrape y, si falla, un error diagnóstico.
Un target down prueba descubrimiento, pero no prueba métricas utilizables.
Para consultar up sin dejar un port-forward:
prom_query() {
local encoded
encoded="$(python3 -c \
'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1],safe=""))' "$1")"
kubectl get --raw \
"/api/v1/namespaces/monitoring/services/monitoring-kube-prometheusprometheus:9090/proxy/api/v1/query?query=$encoded"
}
prom_query 'up{namespace="taskflow-obs-scrape",job="taskflow-scrape-svc"}'

Interpretación:
ResultadoSignificado Sin serieNo hay target scrapeado para ese selector o la serie ya no está
disponible up = 0 Target descubierto, último scrape fallido up = 1 Último scrape exitoso
health=up en targets y up=1 son las dos comprobaciones usadas por la respuesta automática. No
basta con que el CR figure como creado.

Tráfico y verificación del Counter
kubectl apply -f load-generator.yaml
kubectl -n taskflow-obs-scrape wait \
--for=condition=Ready pod/taskflow-scrape-loadgen --timeout=180s

El único helper envía aproximadamente 4 RPS a /tasks , con sleep 0.25 , y usa recursos limitados.
Antes de iniciarlo se guarda el valor de esta consulta:
sum(taskflow_scrape_requests_total{namespace="taskflow-obs-scrape",job="taskflow-scrape-svc"})

Después se espera con polling que el valor sea estrictamente mayor que el valor base; no se
presume que aplicar el Pod ya generó un scrape. Consulta:
prom_query 'sum(taskflow_scrape_requests_total{namespace="taskflow-obs-scrape",job="taskflowscrape-svc"})'

La respuesta ejecutable valida tanto el JSON como el número devuelto antes de comparar el
Counter con su valor base.
La métrica directa del Service también debe ser mayor que cero. Esto separa dos hechos: la
aplicación recibió requests y Prometheus observó el incremento.
Cuando se deja de generar tráfico, el Counter no vuelve a cero: un Counter es monotónico
mientras viva el proceso. Un recreo del Pod puede reiniciarlo y rate / increase están diseñados
para manejar esos resets.

Respuesta automática
Desde la raíz del repositorio:
bash 09/soluciones/02_lab_servicemonitor_y_descubrimiento.answers.sh

La respuesta genera los manifiestos si faltan y verifica, con rollout, readiness, polling y timeouts:
1. Counter válido y endpoints Ready antes del ServiceMonitor. 2. Anotación
prometheus.io/scrape=true presente y cero targets propios en la baseline. 3. Labels del Service,
namespaceSelector , selector y puerto del ServiceMonitor. 4. Target activo con health=up y consulta
up=1 . 5. Counter directo positivo y Counter scrapeado mayor que su valor base. 6. Eliminación del
helper al finalizar (y intento de eliminación al salir por error).
Cualquier timeout o comprobación fallida devuelve un código distinto de cero. No se usan esperas
fijas como sustituto de las condiciones observables.

Diagnóstico de target health
SíntomaRevisión No hay target en baseline ni después release=monitoring , selector de Services y
namespaceSelector No hay endpointsSelector del Service, labels del Pod y readiness Target
down port: http , targetPort , ruta /metrics , red y lastError del target up no devuelve
serieSelector PromQL, recarga de Prometheus y primera scrape Target UP pero Counter
vacíoNombre/HELP/TYPE en /metrics , labels y ventana de scrape Counter directo sube pero
Prometheus noIntervalo, timestamp del último scrape y valor base usado

devops-taskflow · módulo 09 · 02_lab_servicemonitor_y_descubrimiento

