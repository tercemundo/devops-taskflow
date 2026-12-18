MÓDULO 08 · PROYECTO INTEGRADOR

04_lab_ingress_microservicios
Desafío · 04_lab_ingress_microservicios

Objetivo
Resolver el ejercicio 04_lab_ingress_microservicios del módulo 08. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-app-ingress

Namespace

taskflow-app

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Qué cambia respecto del lab 03
En el lab 03 se llegaba por port-forward (un túnel de kubectl ). Eso sirve para probar, pero no es
cómo un usuario real entra al servicio: hace falta un punto de entrada estable en el puerto 80/443
con reglas de enrutado. Ese es el Ingress.
usuario
Traefik (Ingress)
Services
│
│
Host: taskflow.local ─────────► ├─ path /
──► frontend:8080 ──► backend:8000
│
├─ path /api/
──► (lo hace el frontend)
│
└─ path /audit ──► audit-worker:8001
▼
(stripPrefix /audit)
navegador
kube-system/traefik

Antes (lab 03)Ahora (lab 04) kubectl port-forward Ingress con host + reglas de path Túnel
efímeroPunto de entrada estable Un solo consumidorTodos los pods del Service, balanceados por
Traefik

El Ingress del frontend
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
name: taskflow
namespace: taskflow-app
spec:
ingressClassName: traefik
# ← el ingressClass real del k3d
rules:
- host: taskflow.local
http:
paths:
- path: /
pathType: Prefix
backend:
service:
name: frontend
port: {number: 8080}

Todo entra al frontend. El frontend (nginx) sirve la SPA y hace proxy_pass de /api/ al backendapi:8000 . Por eso el Ingress del backend no existe: el frontend es el único borde que conoce el
mundo exterior.
Por qué ingressClassName: traefik y no nginx . Este clúster (k3d) trae
Traefik como controlador; no hay nginx-ingress. Un Ingress sin
ingressClassName queda sin controlador y nunca se enruta. El k3d del

curso usa traefik .

Repartir un host entre dos microservicios
El audit-worker es el segundo microservicio. En el lab 03 lo probábamos llamándolo por DNS
interno. Acá lo exponemos en el mismo host, en /audit :

# Ingress taskflow-audit
- path: /audit
pathType: Prefix
backend: {service: {name: audit-worker, port: {number: 8001}}}

Pero el audit-worker define sus rutas como /health/live y /events (sin /audit ). Sin quitar el
prefijo, Traefik pediría /audit/health/live al servicio y recibiría un 404. Se usa un Middleware
stripPrefix :
apiVersion: traefik.io/v1alpha1
kind: Middleware
metadata:
name: strip-audit
spec:
stripPrefix:
prefixes: ["/audit"]

annotations:
traefik.ingress.kubernetes.io/router.middlewares: taskflow-app-strip-audit@kubernetescrd

La referencia namespace-nombre@kubernetescrd . Traefik nombra los
Middleware como CRD con el formato <namespace>-<nombre>@kubernetescrd . Si se
escribe mal, el Ingress se acepta pero la ruta da 404 y el error sólo
aparece en los logs de Traefik. La answers.sh verifica el resultado real: que
/audit/health/live devuelva {"status":"ok"} del audit-worker.

Cómo se prueba sin tocar `/etc/hosts`
El Ingress enruta por el header Host . Para no escribir en /etc/hosts , se manda el header explícito
contra el puerto del host que publica Traefik:
PORT=$(docker ps --filter name=k3d-tf-lab-serverlb --format '{{.Ports}}' \
| grep -oE '0\.0\.0\.0:[0-9]+->80/tcp' | sed -E 's/.*:([0-9]+)->80.*/\1/' | head -1)
# PORT=18082 en este entorno
curl -s -H 'Host: taskflow.local' http://127.0.0.1:$PORT/
# SPA
curl -s -H 'Host: taskflow.local' http://127.0.0.1:$PORT/api/tasks
# API
curl -s -H 'Host: taskflow.local' http://127.0.0.1:$PORT/audit/health/live

/
-> 200 (text/html)
/api/tasks
-> 200 (JSON)
/audit/health/live -> {"status":"ok"}

Un bug de parsing que salió acá. grep -oE '[0-9]+' sobre
0.0.0.0:18082->80/tcp devuelve primero el 0 de 0.0.0.0 , no el 18082 .

Hay que extraer con sed -E 's/.*:([0-9]+)->80.*/\1/' . El port-forward
"funcionaba" porque el puerto se fijaba a mano; el Ingress real expuso el

error.

Un host desconocido no debe caer en taskflow
Si ningún router matchea el Host , Traefik responde 404. Es la prueba de que el enrutado es por
host y no un catch-all:
curl -s -o /dev/null -w '%{http_code}' -H 'Host: otro.local' http://127.0.0.1:$PORT/
# 404

Por qué importa. Un host mal escrito o un defaultBackend accidental
haría que *cualquier* dominio llegue a tu app. Verificar el 404 de un host
ajeno confirma que la regla es específica.

Verificaciones del `answers.sh`
#Verificación 1Escenario y stack base (lab 03) presentes 2Puerto del host de Traefik descubierto
3Los dos Ingress existen, clase traefik , host correcto 4Middleware strip-audit con prefijo /audit
5Ruta / responde 200 tras propagarse 6 GET / devuelve text/html y contiene #root (SPA) 7 POST
+ GET /api/tasks persisten la tarea 8 /audit/health/live llega al audit-worker (stripPrefix OK)
9Host desconocido → 404 10El evento de /api/ aparece en el log del audit-worker
RESULTADO: todas las verificaciones OK

Errores comunes
SíntomaCausaSolución Ingress existe pero 404 siempreFalta ingressClassName: traefik Agregarlo
(o el ingressClass por defecto) /audit/... da 404 stripPrefix mal escrito o sin la
anotaciónRevisar router.middlewares y el nombre ns-nombre@kubernetescrd /api/ da 502El
frontend no alcanza el backendProbar /api/ por port-forward al frontend Todo da 404El host no
coincide exacto Host debe ser taskflow.local (sin puerto) port =0 al descubrir el puerto grep [09]+ agarra el 0 de 0.0.0.0 Usar sed para extraer ->80 Cambios no se aplicanTraefik cachea rutas
unos segundosEsperar 1–2 s y reintentar pathType: ImplementationSpecific Comportamiento
depende del controladorUsar Prefix / Exact explícito

Para producción (lo que el lab **no** hace)
LabProducción HTTP en :18082 TLS con cert-manager (Let's Encrypt) + redirect 80→443 Host falso
( taskflow.local )DNS real + dominios por entorno Sin límites de tráficoRate limiting y WAF
(Middleware/plugin) Health /audit público sin authAutenticación en el borde (ForwardAuth/OAuth)
Un Ingress por servicioGateway API (HTTPRoute) como estándar moderno Sin timeouts
afinados proxy-read-timeout , retries y circuit breaking

devops-taskflow · módulo 08 · 04_lab_ingress_microservicios

