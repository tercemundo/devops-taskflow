MÓDULO 09 · OBSERVABILIDAD

PromQL, recording rules y SLO
Desafío · 03_lab_promql_recording_rules_y_slo

Objetivo
Resolver el ejercicio PromQL, recording rules y SLO del módulo 09. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-observabilidad-slo

Imágenes

busybox:1.36, python:3.12-alpine

Consigna
1. Aplica slo-app.yaml y slo-load-generator.yaml; espera los Pods Ready.
2. Aplica servicemonitor.yaml y comprueba que Prometheus scrapea el counter taskflow_slo_*.
3. Aplica prometheus-rule.yaml y espera las reglas taskflow-slo.rules en /api/v1/rules.
4. Consulta RPS, error ratio, objetivo y error budget consumido/restante con la API de Prometheus.
5. Explica rate/increase, la ventana [2m] y la relación SLO=0.90 / presupuesto=0.10.
6. Usa el answers.sh para generar datos y verificar los cálculos; no uses port-forward persistente.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Requisitos y límites
Se necesita kubectl , python3 y un clúster con kube-prometheus-stack. Este lab **no instala** el
stack ni modifica su configuración. Comprueba estos objetos antes de empezar:
kubectl get ns monitoring
kubectl -n monitoring get svc \
monitoring-kube-prometheus-prometheus \
monitoring-kube-prometheus-alertmanager
kubectl get crd prometheusrules.monitoring.coreos.com \
servicemonitors.monitoring.coreos.com

El Service de Prometheus es monitoring-kube-prometheus-prometheus:9090 . Las consultas de la
respuesta ejecutable pasan por el service proxy del apiserver; no se abre ningún port-forward
persistente ni se muestran credenciales.

Desplegar la aplicación y generar datos
kubectl create namespace taskflow-obs-slo \
--dry-run=client -o yaml | kubectl apply -f kubectl apply -f slo-app.yaml -f slo-load-generator.yaml
kubectl -n taskflow-obs-slo rollout status deploy/taskflow-slo-app --timeout=240s
kubectl -n taskflow-obs-slo rollout status deploy/taskflow-slo-load --timeout=180s
kubectl -n taskflow-obs-slo get pods,svc,endpoints -o wide

El load generator reintenta incluso cuando /error devuelve 500. El 500 es el dato intencional del
ejercicio, no un fallo del generador. La proporción esperada es aproximadamente 500 / (200 +
500) = 1/10 = 0,10 .
### ServiceMonitor real
kubectl apply -f servicemonitor.yaml
kubectl -n monitoring get servicemonitor taskflow-slo-app -o yaml

El ServiceMonitor está en monitoring con release: monitoring , selecciona el Service
app=taskflow-slo-app y limita namespaceSelector.matchNames a taskflow-obs-slo . Su endpoint usa
el puerto nombrado http , /metrics , intervalo de 15 s y timeout de 10 s. No basta con crear el CR:
hay que comprobar que el target esté activo y que el counter aparezca en Prometheus.
Para inspeccionar el target sin depender del nombre de job generado por una versión concreta
del chart:
up{namespace="taskflow-obs-slo",service="taskflow-slo-svc"}

Debe devolver 1 . Si no devuelve series, todavía no tiene sentido interpretar un rate o un error
ratio.

Consultar Prometheus por el service proxy
Definí el prefijo una sola vez:

PROM_PROXY='/api/v1/namespaces/monitoring/services/http:monitoring-kube-prometheusprometheus:9090/proxy'
kubectl get --raw="${PROM_PROXY}/api/v1/rules" > /tmp/lab-observabilidad-slo/rules.json
python3 -m json.tool /tmp/lab-observabilidad-slo/rules.json | less

Para consultas PromQL hay que URL-encodear el parámetro. Este helper local no crea ningún
proceso persistente:
prom_query() {
local query="$1" encoded
encoded="$(python3 -c \
'import sys; from urllib.parse import quote; print(quote(sys.argv[1], safe=""))' \
"$query")"
kubectl get --raw="${PROM_PROXY}/api/v1/query?query=${encoded}"
}
prom_query 'sum(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03"})'
prom_query 'sum(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03",status="500"})'

Esperá con polling hasta que ambas consultas tengan un valor positivo. La respuesta .answers.sh
hace esa espera y aborta en lugar de aprobar una consulta vacía.

Recording rules y PromQL
Aplicá las reglas propias:
kubectl apply -f prometheus-rule.yaml
kubectl -n monitoring get prometheusrule taskflow-slo-rules
kubectl get --raw="${PROM_PROXY}/api/v1/rules" \
| python3 -c 'import json,sys; d=json.load(sys.stdin); print([(g["name"], [r["name"] for r in
g["rules"]]) for g in d["data"]["groups"] if g["name"] == "taskflow-slo.rules"])'

El grupo taskflow-slo.rules evalúa cada 15 s y contiene:
Serie recordingExpresión conceptual taskflow_slo_requests_per_second sum(rate(counter[2m]))
taskflow_slo_errors_per_second sum(rate(counter{status="500"}[2m]))
taskflow_slo_error_ratio errores/s ÷ requests/s taskflow_slo_objective vector(0.90)
taskflow_slo_error_budget 1 - objetivo taskflow_slo_error_budget_consumed error_ratio /
error_budget taskflow_slo_error_budget_remaining 1 - consumido

Las reglas recording guardan resultados como series nuevas. Se consultan como cualquier
métrica, por ejemplo:
taskflow_slo_requests_per_second
taskflow_slo_errors_per_second
taskflow_slo_error_ratio
taskflow_slo_objective
taskflow_slo_error_budget_consumed
taskflow_slo_error_budget_remaining

### rate frente a increase
rate(taskflow_slo_http_requests_total[2m]) estima el incremento por segundo

en la ventana. Es la expresión adecuada para RPS.
increase(taskflow_slo_http_requests_total[2m]) estima el **incremento total en

esos 120 segundos**. Para un counter ideal, increase ≈ rate * 120 .

Ambas funciones entienden resets de counters y extrapolan cuando los extremos de
la ventana no coinciden exactamente con samples. No conviene calcular RPS restando dos valores
crudos sin contemplar esos detalles.
[2m] no significa que haya que esperar exactamente dos minutos para obtener cualquier

valor, pero sí hacen falta suficientes samples dentro de la ventana. Con scraping de 15 s, el polling
evita confundir “sin datos todavía” con “cero requests”.
Consulta de contraste que ejecuta también la respuesta:
sum(increase(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03"}[2m]))
sum(increase(taskflow_slo_http_requests_total{taskflow_lab="observabilidad-03",status="500"}
[2m]))

La proporción increase_500 / increase_total debe ser compatible con taskflow_slo_error_ratio ;
no se exige igualdad bit a bit porque las reglas y las consultas pueden evaluarse en instantes
distintos.
Este escenario no agrega un histograma: el objetivo es centrar la práctica en tasas y SLO. Si lo
extendés con taskflow_slo_http_duration_seconds_bucket , el cuantil debe agrupar por le :
histogram_quantile(0.95,
sum by (le) (rate(taskflow_slo_http_duration_seconds_bucket[2m])))

Sin sum by (le) se pueden obtener resultados incorrectos o NaN cuando hay varias series de
buckets.

SLO y error budget: cálculo esperado
El objetivo del ejercicio es 90 % de requests exitosos:
objetivo
error_ratio
error_budget
error_budget_consumido
error_budget_restante

= 0,90
= errores / requests
= 1 - objetivo = 0,10
= error_ratio / 0,10
= 1 - consumido

Con el tráfico 9:1, error_ratio ≈ 0,10 , por lo que el presupuesto consumido debe quedar cerca de
1 (100 %) y el restante cerca de 0 . Las fluctuaciones son normales por el muestreo y por los
distintos instantes de evaluación. Un valor negativo de restante significa que se superó el
presupuesto, no que la consulta sea inválida.
La fórmula de PromQL usada para el consumo es:
taskflow_slo_error_ratio / taskflow_slo_error_budget

En un SLO real se define también la ventana de cumplimiento (por ejemplo 30 días) y se usan
ventanas cortas/largas para alertar por velocidad de consumo. Aquí [2m] es sólo una ventana
didáctica para observar datos rápidamente; no representa un SLO mensual.
Si no hay requests, la división de errores/RPS puede quedar sin datos en vez de ser cero. Eso es
preferible a afirmar que el servicio cumple: primero hay que verificar scraping, tráfico y series
recording, como hace el answers.sh .

Respuesta automática y verificaciones
Desde la raíz del repositorio:
bash 09/soluciones/03_lab_promql_recording_rules_y_slo.answers.sh

Si falta algún manifiesto, la respuesta ejecuta el setup. Luego:
1. crea sólo el namespace y los recursos taskflow-slo-* ; 2. espera los Deployments y datos
200/500 reales; 3. hace polling de /api/v1/rules hasta encontrar las siete reglas saludables; 4.
espera las siete series taskflow_slo_* con valores finitos; 5. comprueba error_ratio =
errores/RPS , presupuesto = 1 - objetivo , consumido = ratio/presupuesto y restante = 1 consumido ; 6. contrasta increase[2m] con el ratio y termina con un checklist de código de salida.
No se considera éxito un vector vacío, NaN o una regla con lastError .

Errores comunes
ProblemaCausa probableRevisión No hay taskflow_slo_http_requests_total ServiceMonitor no
seleccionado o Pods sin endpoints get servicemonitor , get endpoints , up{namespace="taskflow-obsslo"} El grupo no aparece en /api/v1/rules Falta CRD, label release o Prometheus todavía no
recargó get prometheusrule -o yaml , esperar polling y revisar lastError error_ratio vacíoNo hay
tráfico o aún no hay dos samples para rate Esperar load generator y counter crudo positivo Ratio
lejano de 0,10Se consultó otra aplicación o el load generator no está activoFiltrar taskflow_lab ,
revisar taskflow-slo-load NaN en un cuantil al extender el labBuckets sin agrupar por le o
histograma sin datos sum by (le) y ventana con samples Error de URL al consultarPromQL sin URLencodear o Service/puerto incorrectosUsar el helper prom_query y el Service ...:9090

devops-taskflow · módulo 09 · 03_lab_promql_recording_rules_y_slo

