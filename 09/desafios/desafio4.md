MÓDULO 09 · OBSERVABILIDAD

Alertmanager: rutas, grouping, silencios e
inhibición
Desafío · 04_lab_alertmanager_rutas_silencios_e_inhibicion

Objetivo
Resolver el ejercicio Alertmanager: rutas, grouping, silencios e inhibición del módulo 09. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-observabilidad-alertmanager

Imágenes

curlimages/curl:8.10.1

Consigna
1. Aplica namespace.yaml, prometheus-rule.yaml y alertmanager-config.yaml.
2. Espera TaskFlowObsCritical y TaskFlowObsWarning firing en Prometheus y Alertmanager.
3. Comprueba que la crítica inhibe la warning por taskflow_inhibition_key=shared.
4. Crea una silencio acotada sólo para TaskFlowObsCritical con comentario propio.
5. Verifica silencedBy e inhibitedBy por separado; no uses webhooks ni notificaciones reales.
6. El answers.sh guarda los IDs creados; el cleanup borra sólo esos IDs y sus objetos.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Requisitos y seguridad
Se necesita kubectl , python3 y kube-prometheus-stack con estas CRDs y Services:
kubectl get ns monitoring
kubectl -n monitoring get svc \
monitoring-kube-prometheus-prometheus \
monitoring-kube-prometheus-alertmanager
kubectl get crd prometheusrules.monitoring.coreos.com \
alertmanagerconfigs.monitoring.coreos.com

Prometheus: monitoring-kube-prometheus-prometheus:9090 .
Alertmanager: monitoring-kube-prometheus-alertmanager:9093 .
Los dos recursos de configuración del lab tienen release: monitoring .
Los receivers taskflow-obs-noop , taskflow-obs-critical y
taskflow-obs-warning no tienen webhooks, email ni otro notificador. No se envían

notificaciones reales ni se usan productos externos.
Las lecturas usan el service proxy del apiserver. Sólo el POST/DELETE de silencios
usa un Pod curl propio, nombrado y eliminado por el cleanup. No hay port-forward persistente ni
secretos en la salida.

Generar y aplicar el escenario
bash 09/scripts/04_lab_alertmanager_rutas_silencios_e_inhibicion.sh
cd /tmp/lab-observabilidad-alertmanager
ls
# alertmanager-config.yaml curl-helper.yaml namespace.yaml prometheus-rule.yaml
kubectl apply -f namespace.yaml
kubectl apply -f prometheus-rule.yaml -f alertmanager-config.yaml
kubectl -n monitoring get prometheusrule taskflow-alertmanager-rules
kubectl -n monitoring get alertmanagerconfig taskflow-alertmanager-routing

Las reglas no dependen de una aplicación ni de tráfico: ambas usan vector(1) y for: 20s , por lo
que el disparo es controlado y repetible.
AlertaSeverityLabels de aislamiento TaskFlowObsCritical critical taskflow_lab=observabilidad-04 ,
taskflow_inhibition_key=shared TaskFlowObsWarning warning las mismas labels de laboratorio y key
La key compartida es intencional: permite relacionar la fuente y el objetivo de la inhibición sin usar
alertname , que es distinto en las dos alertas.
Ambas alertas también declaran namespace: monitoring . Al concatenar un AlertmanagerConfig , el
operador agrega esa label a sus matchers por seguridad. Si las alertas no la incluyen, la
configuración se recarga pero la inhibición nunca coincide.
### Qué define el AlertmanagerConfig
La ruta raíz sólo selecciona taskflow_lab=observabilidad-04 y usa un receiver no-op.
Las rutas hijas separan severity=critical y severity=warning hacia receivers no-op
diferentes. Así se puede inspeccionar el ruteo sin enviar nada.

groupBy: [taskflow_lab, alertname] define cómo se agrupan notificaciones.
groupWait=5s , groupInterval=10s y repeatInterval=1h controlan tiempos de notificación, no el

estado de las reglas.
La regla de inhibición toma como fuente una alerta propia critical y como objetivo
una propia warning ; exige igualdad de taskflow_inhibition_key . No selecciona alertas de otros
labs.

Esperar reglas y alertas firing
Definí los proxies para inspección:
PROM_PROXY='/api/v1/namespaces/monitoring/services/http:monitoring-kube-prometheusprometheus:9090/proxy'
AM_PROXY='/api/v1/namespaces/monitoring/services/http:monitoring-kube-prometheusalertmanager:9093/proxy'
kubectl get --raw="${PROM_PROXY}/api/v1/rules" > prometheus-rules.json
kubectl get --raw="${AM_PROXY}/api/v2/alerts?
active=true&silenced=true&inhibited=true&unprocessed=true" > alertmanager-alerts.json

En /api/v1/rules debe existir el grupo taskflow-alertmanager.rules , con ambas reglas
health="ok" y sin lastError . Para consultar el estado de Prometheus:
ALERTS{taskflow_lab="observabilidad-04",alertname=~"TaskFlowObs(Critical|Warning)"}

Hay que hacer polling hasta que ambas tengan alertstate="firing" ; una respuesta vacía no
demuestra que una alerta esté inhibida o silenciada.
### pending y firing
Cuando la expresión vector(1) se vuelve verdadera, la alerta comienza en pending . Debe
mantenerse verdadera durante todo for: 20s para pasar a firing . Si deja de cumplirse antes,
desaparece el pending. Prometheus es quien evalúa estos estados; Alertmanager recibe alertas
firing y luego decide si las suprime por inhibición o silencio.
En la API v2 de Alertmanager, una alerta activa tiene status.state="active" . Una alerta suprimida
tiene status.state="suppressed" , pero la causa se distingue por silencedBy o inhibitedBy , no
simplemente por que desaparezca de una lista.

Probar primero la inhibición, sin silencios
Antes de crear cualquier silencio, esperá esta combinación en GET /api/v2/alerts :
AlertaEstado esperadoComprobación adicional TaskFlowObsCritical active silencedBy e
inhibitedBy vacíos TaskFlowObsWarning suppressed inhibitedBy contiene el fingerprint de la
crítica
El fingerprint es el identificador que devuelve Alertmanager para la alerta fuente. La respuesta
ejecutable exige esa relación exacta; no cuenta una warning suppressed como prueba si no puede
vincularla con esa fingerprint.
Un ejemplo de inspección (sin imprimir otros campos) es:

python3 - alertmanager-alerts.json <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
alerts = json.load(f)
for a in alerts:
labels = a.get('labels', {})
if labels.get('taskflow_lab') == 'observabilidad-04':
print(labels.get('alertname'), a.get('status', {}))
PY

Esto demuestra inhibición, no grouping: la warning sigue existiendo y Prometheus la sigue
evaluando; Alertmanager suprime su notificación porque la crítica comparte la key de inhibición.

Crear una silencio acotada sólo para la crítica
El setup incluye curl-helper.yaml . Creá el helper propio y esperá que esté Ready:
kubectl apply -f curl-helper.yaml
kubectl -n monitoring wait --for=condition=Ready \
pod/taskflow-obs-alertmanager-curl --timeout=180s

El helper está en monitoring para que el cleanup pueda borrar primero los silencios y después el
namespace de aplicación. No expone puertos del host.
La silencio debe tener dos matchers de igualdad: alertname=TaskFlowObsCritical y
taskflow_lab=observabilidad-04 . El siguiente ejemplo genera tiempos RFC3339 y un comentario
identificable, sin usar valores secretos:
SILENCE_TOKEN="taskflow-observabilidad-04-$(date +%s)-$$"
python3 - "$SILENCE_TOKEN" > silence.json <<'PY'
import datetime, json, sys
now = datetime.datetime.now(datetime.timezone.utc)
end = now + datetime.timedelta(minutes=15)
fmt = lambda t: t.strftime('%Y-%m-%dT%H:%M:%SZ')
print(json.dumps({
'matchers': [
{'name': 'alertname', 'value': 'TaskFlowObsCritical',
'isRegex': False, 'isEqual': True},
{'name': 'taskflow_lab', 'value': 'observabilidad-04',
'isRegex': False, 'isEqual': True},
],
'startsAt': fmt(now),
'endsAt': fmt(end),
'createdBy': 'taskflow-observabilidad-04',
'comment': 'Silencio acotado sólo para la crítica del lab; ' + sys.argv[1],
}))
PY
RESPONSE="$(kubectl -n monitoring exec -i taskflow-obs-alertmanager-curl -- \
curl --silent --show-error --fail-with-body \
--request POST --header 'Content-Type: application/json' \
--data-binary @- http://monitoring-kube-prometheus-alertmanager:9093/api/v2/silences \
< silence.json)"
SILENCE_ID="$(printf '%s' "$RESPONSE" | python3 -c \
'import json,sys; print(json.load(sys.stdin)["silenceID"])')"
printf '%s\n' "$SILENCE_ID" >> silence-ids
printf 'Silencio propio creado: %s\n' "$SILENCE_ID"

El archivo local silence-ids es deliberado: el cleanup no busca silencios por un selector amplio ni
borra todos los silencios; sólo hace DELETE de IDs guardados por este ejercicio. La respuesta

ejecutable además valida el formato del ID antes de usarlo en una ruta y agrega un token único al
comentario.
Para confirmar el objeto creado:
kubectl get --raw="${AM_PROXY}/api/v2/silences" > silences.json
python3 - "$SILENCE_ID" silences.json <<'PY'
import json, sys
with open(sys.argv[2], encoding='utf-8') as f:
silences = json.load(f)
for silence in silences:
if silence.get('id') == sys.argv[1]:
print({k: silence.get(k) for k in ('id', 'createdBy', 'comment', 'startsAt', 'endsAt')})
print(silence.get('matchers'))
PY

Debe tener vigencia de aproximadamente 15 minutos, createdBy propio y exactamente los dos
matchers anteriores. No se debe “probar” el silencio borrando alertas ni modificando el Secret de
configuración del stack.

Separar silencio de inhibición
Después de que Alertmanager procese el silencio, consultá de nuevo GET /api/v2/alerts y verificá
estas cuatro cosas de forma independiente:
1. La crítica propia está suppressed y su status.silencedBy contiene el nuevo ID. 2. La warning
propia no contiene ese ID en silencedBy . 3. La warning sigue suppressed , pero inhibitedBy
contiene la fingerprint de la crítica, tal como antes del silencio. 4. Ningún objeto de otra alerta
tiene ese ID en silencedBy .
Por tanto, no es correcto decir simplemente “la warning desapareció porque la silencié”: el silencio
creado apunta sólo a la crítica, mientras que la warning está inhibida por la relación
critical→warning. La respuesta ejecutable espera y valida ambas listas para evitar esa afirmación
ambigua. Un silencio tampoco cambia el estado firing de la regla en Prometheus.
### Diferencia conceptual
MecanismoDónde actúaQué cambia GroupingRuta de AlertmanagerAgrupa notificaciones y define
esperas/intervalos; no inhibe alertas InhibitionAlertmanager, con fuente y targetSuprime el target
cuando la fuente cumple matchers y labels equal ; deja evidencia en inhibitedBy
SilenceAlertmanager, durante un intervaloSuprime alertas que coinciden con matchers; deja IDs
en silencedBy Pending/firingEvaluación de PrometheusIndica si se cumplió for ; no es un
silencio ni una inhibición

Respuesta automática
bash 09/soluciones/04_lab_alertmanager_rutas_silencios_e_inhibicion.answers.sh

La respuesta:
crea taskflow-obs-alerts , aplica sólo los objetos taskflow-* del lab y levanta
el helper curl nombrado;
si hay IDs de una corrida anterior, elimina únicamente esos IDs antes de repetir la
prueba, conservando el archivo si algo falla;

espera reglas saludables y ambas alertas firing;
comprueba primero la inhibición mediante la fingerprint fuente;
crea una silencio de 15 minutos con comentario/token propio, guarda su ID en
/tmp/lab-observabilidad-alertmanager/silence-ids y verifica matchers;

espera los efectos y comprueba por separado silencedBy e inhibitedBy ;
termina con verificaciones y código de salida distinto de cero si no hay evidencia.
El helper queda disponible hasta el cleanup para poder repetir consultas; no queda un portforward ni un proceso local en background.

Errores comunes
ProblemaCausa probableRevisión no matches for kind AlertmanagerConfig Falta CRD del
operator kubectl get crd alertmanagerconfigs.monitoring.coreos.com La config no tiene efectoFalta
release: monitoring , namespace o selector del stack get alertmanagerconfig -o yaml , esperar
recarga Ambas alertas quedan pendingNo transcurrió for o la regla cambióEsperar polling de
ALERTS y revisar /api/v1/rules Warning no está inhibidaNo coinciden taskflow_inhibition_key o
la config no cargóComparar labels y inhibitedBy , no sólo state La crítica ya estaba
silenciadaQuedó un silencio propio de una corrida anteriorRevisar silence-ids ; no borrar silencios
ajenos silencedBy no apareceSilencio aún pending, matchers distintos o propagación
incompletaRevisar startsAt , endsAt , matchers y repetir GET No se puede crear el silencioHelper
sin DNS/imagen o Service incorrecto wait pod , Service ...:9093 y curl --max-time Se quiere
limpiar sin clústerLos IDs son la única referencia seguraEl cleanup conserva WORK_DIR si hay IDs
pendientes; reintentar con el clúster

devops-taskflow · módulo 09 · 04_lab_alertmanager_rutas_silencios_e_inhibicion

