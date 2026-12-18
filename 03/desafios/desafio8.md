MÓDULO 03 · KUBERNETES

Service ClusterIP y NetworkPolicy ingress
Desafío · 08_lab_services_y_networkpolicy

Objetivo
Resolver el ejercicio Service ClusterIP y NetworkPolicy ingress del módulo 03. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-network

Imágenes

busybox:1.36, nginx:1.27-alpine

Consigna
1. Crea el namespace taskflow-net y aplica web.yaml y clients.yaml.
2. Espera las 3 réplicas y verifica que web-svc tenga 3 endpoints.
3. Antes de aplicar políticas, prueba HTTP desde client-allowed y client-denied: kubectl -n taskflownet exec <cliente> -- wget -q -O /dev/null -T 3 http://web-svc/
4. Aplica networkpolicy-default-deny.yaml y comprueba con polling que ambos clientes fallan.
5. Aplica networkpolicy-allow-allowed.yaml: allowed debe responder y denied debe seguir
fallando.
6. Usa timeouts y reintentos; no evalues una política con un único intento inmediato.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Namespace, aplicación y clientes
kubectl create namespace taskflow-net --dry-run=client -o yaml | kubectl apply -f kubectl apply -f web.yaml -f clients.yaml
kubectl -n taskflow-net rollout status deployment/web --timeout=240s
kubectl -n taskflow-net wait --for=condition=Ready pod/client-allowed --timeout=180s
kubectl -n taskflow-net wait --for=condition=Ready pod/client-denied --timeout=180s

Todavía no apliques las NetworkPolicies: primero hace falta demostrar que la conectividad
funciona sin restricciones.
### Service y 3 endpoints
kubectl -n taskflow-net get svc web-svc -o wide
kubectl -n taskflow-net get endpoints web-svc
kubectl -n taskflow-net get endpointslice -l kubernetes.io/service-name=web-svc

El Service usa selector: app: web , igual que las labels de la plantilla del Deployment. Deben
aparecer 3 direcciones Ready, una por réplica. Para contar sólo direcciones del campo
addresses (no notReadyAddresses ):
kubectl -n taskflow-net get endpoints web-svc \
-o jsonpath='{.subsets[*].addresses[*].ip}{"\n"}'

ClusterIP da una IP virtual y un nombre DNS interno. Kube-proxy dirige las nuevas conexiones a

endpoints sanos; no hace falta conocer las IP individuales de los Pods.

Pruebas HTTP con polling y timeout
Un único intento inmediatamente después de kubectl apply puede ser engañoso: la propagación
de una política al dataplane es asíncrona. Esta función usa exactamente el wget de BusyBox, con
timeout de 3 s, y exige dos resultados consecutivos iguales:
http_desde() {
kubectl -n taskflow-net exec "$1" -- \
wget -q -O /dev/null -T 3 http://web-svc/ >/dev/null 2>&1
}
esperar_http() { # $1=Pod, $2=exito|fallo, $3=timeout total
local pod="$1" esperado="$2" limite="$3" resultado racha=0
local deadline=$((SECONDS + limite))
while (( SECONDS < deadline )); do
if http_desde "$pod"; then resultado=exito; else resultado=fallo; fi
if [[ "$resultado" == "$esperado" ]]; then
racha=$((racha + 1))
else
racha=0
fi
(( racha >= 2 )) && return 0
sleep 2
done
return 1
}

En / , nginx responde normalmente 200 ; con este wget silencioso usamos su código de salida
como criterio de éxito HTTP. El timeout evita que un paquete descartado deje colgada la prueba.

### 3.1 Antes de las políticas: ambos deben tener éxito
esperar_http client-allowed exito 60
esperar_http client-denied exito 60

Si esto falla, todavía no corresponde diagnosticar NetworkPolicy: revisá endpoints, DNS, imagen de
los clientes y estado del Service.

Default-deny ingress
kubectl apply -f networkpolicy-default-deny.yaml
kubectl -n taskflow-net get networkpolicy web-default-deny -o yaml

La política selecciona app: web , declara policyTypes: [Ingress] y no tiene reglas ingress . Por eso
deniega todo nuevo ingreso a esos Pods. No selecciona a los clientes ni configura Egress .
Comprobar que ahora ambos clientes fallan de forma sostenida:
esperar_http client-allowed fallo 60
esperar_http client-denied fallo 60

Los intentos permitidos anteriormente no son una excepción persistente: cada llamada a wget
abre una conexión nueva. Si ambos siguen teniendo éxito durante todo el polling, el motivo más
probable es que el CNI no esté aplicando NetworkPolicy.

Excepción sólo para `access=allowed` en TCP/80
kubectl apply -f networkpolicy-allow-allowed.yaml
kubectl -n taskflow-net describe networkpolicy web-allow-allowed

La segunda política selecciona los mismos Pods app=web y agrega esta única entrada:
ingress:
- from:
- podSelector:
matchLabels:
access: allowed
ports:
- protocol: TCP
port: 80

Al no tener namespaceSelector , ese podSelector busca Pods en el mismo namespace que la
política. Las políticas que seleccionan un Pod se combinan de forma aditiva: default-deny
establece el aislamiento y la segunda abre solamente esa excepción.
Verificación final:
esperar_http client-allowed exito 60
esperar_http client-denied fallo 60

Momento client-allowed client-denied Sin políticaséxito / nginx 200éxito / nginx 200 Sólo defaultdenytimeout / fallotimeout / fallo Default-deny + allowéxito / nginx 200timeout / fallo
La respuesta ejecutable realiza estas mismas comprobaciones y falla si el resultado no coincide;
no convierte un timeout de espera en un falso éxito.

Conceptos que hay que conservar
Ingress, no egress: estas reglas limitan conexiones que entran a app=web . No
impiden que los Pods web inicien conexiones hacia afuera ni restringen el egress de los clientes.
Para eso harían falta políticas con policyTypes: Egress y reglas egress .
Dependencia del CNI: Kubernetes guarda la intención en la API, pero el plugin de
red debe traducirla a reglas efectivas. Un CNI sin enforcement puede mostrar ambos objetos y
dejar pasar todo el tráfico.
Selector y puerto: el origen permitido es un Pod con access=allowed en
taskflow-net , y únicamente al puerto TCP 80 de los Pods web.

No es autenticación: la label es una identidad de red declarativa para este
ejercicio, no un mecanismo de autenticación de aplicación.

Respuesta automática y verificaciones finales
Desde la raíz del repositorio:
bash 03/soluciones/08_lab_services_y_networkpolicy.answers.sh

Si falta algún manifiesto, la respuesta ejecuta el setup. Antes de empezar elimina sólo las dos
políticas y los dos clientes bare del lab para obtener una baseline repetible. Al final comprueba: 3
réplicas, 3 endpoints, conectividad inicial de ambos, bloqueo de ambos con default-deny,
recuperación de allowed y bloqueo sostenido de denied.
### Errores comunes
ProblemaCausa probableRevisión Ninguna política bloqueaCNI sin soporte o sin
enforcementDocumentación del CNI y estado de sus Pods Allowed tampoco responde tras
allowLabels distintas o namespace incorrecto get pods --show-labels y describe networkpolicy El
Service no tiene endpointsSelector distinto de app=web o Pods no Ready get pods,endpoints y
describe svc web-svc Resultado cambia entre intentosPropagación asíncrona o prueba sin
timeoutPolling, dos resultados consecutivos y wget -T 3 Se esperaba bloqueo de DNS o
salidaConfusión ingress/egressEste lab sólo define ingress hacia web

devops-taskflow · módulo 03 · 08_lab_services_y_networkpolicy

