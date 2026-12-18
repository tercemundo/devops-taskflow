MÓDULO 03 · KUBERNETES

HPA v2 con carga simulada y metrics-server
Desafío · 14_lab_hpa_carga_simulada

Objetivo
Resolver el ejercicio HPA v2 con carga simulada y metrics-server del módulo 03. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-hpa

Namespace

taskflow-hpa

Consigna
1. Verificá las métricas del clúster: kubectl top nodes (si falla, metrics-server no está instalado:
instalalo antes de continuar).
2. Crea namespace, Deployment y Service: kubectl apply -f ns.yaml -f deployment.yaml -f
service.yaml
3. Esperá el primer Pod: kubectl -n taskflow-hpa rollout status deployment/hpa-web -timeout=180s
4. Aplicá el HPA: kubectl apply -f hpa.yaml
5. Mirá el estado inicial (CURRENT CPU desconocido los primeros 15-30s): kubectl -n taskflow-hpa
get hpa kubectl -n taskflow-hpa describe hpa hpa-web
6. Generá carga desde un Pod cliente (10 requests concurrentes durante 60s): kubectl -n taskflowhpa run carga --rm -it --restart=Never --image=busybox:1.36 -- sh -c 'while true; do wget -q -Ohttp://hpa-web-svc; done' (dejá corriendo unos 60 segundos y cancelá con Ctrl+C).
7. Mirá cómo escala: kubectl -n taskflow-hpa get hpa -w y kubectl -n taskflow-hpa get pod -w
8. Cuando dejes la carga, esperá el período de cooldown y verificá el scale-down: kubectl -n
taskflow-hpa get hpa
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Desplegar y crear el HPA
kubectl apply -f ns.yaml -f deployment.yaml -f service.yaml
kubectl -n taskflow-hpa rollout status deployment/hpa-web --timeout=300s
kubectl apply -f hpa.yaml
kubectl -n taskflow-hpa get hpa

NAME
hpa-web

REFERENCE
Deployment/hpa-web

TARGETS
1%/50%

MINPODS
1

MAXPODS
5

REPLICAS
1

TARGETS aparece en <unknown> hasta que metrics-server entrega la primera medición (unos 15–30

s):
kubectl -n taskflow-hpa get hpa hpa-web \
-o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}{"%"}{"\n"}'

En autoscaling/v2 la CPU actual vive en status.currentMetrics ( currentCPU es de la API v1 y ya
no aparece).

Carga simulada con BusyBox
En una terminal (se corta con Ctrl+C ):
kubectl -n taskflow-hpa run carga --rm -it --restart=Never --image=busybox:1.36 -- \
sh -c 'while true; do wget -q -O- http://hpa-web-svc; done'

O en segundo plano (como hace la respuesta automática), con tiempo acotado:
kubectl -n taskflow-hpa run carga --image=busybox:1.36 --restart=Never -- \
sh -c "end=\$(( \$(date +%s) + 90 )); while [ \$(date +%s) -lt \$end ]; do \
wget -q -O- http://hpa-web-svc >/dev/null 2>&1 || true; done; echo 'carga terminada'"

Ojo con el shell del contenedor: BusyBox sh no tiene la variable SECONDS
de bash. Usá date +%s para medir duración.

Observar el escalamiento
kubectl -n taskflow-hpa get hpa -w
kubectl -n taskflow-hpa get pod -w

Con la carga, la CPU sube por encima del 50 % del request (100 m → objetivo 50 m); el HPA
recalcula cada ~15 s y pide más réplicas:
TARGETS
138%/50%

REPLICAS
5

Al terminar la carga, el HPA baja de vuelta a minReplicas , pero con el período de estabilización
de scale-down por defecto de 5 minutos ( --horizontal-pod-autoscaler-downscale-stabilizationwindow ): no baja en el instante.

Cómo se calcula
Utilización = CPU media observada / request del contenedor .
Con request: 100m y target 50 %, el HPA apunta a 50 m de CPU media.
minReplicas / maxReplicas acotan el resultado; nunca sale de ese rango.

Si TARGETS queda en <unknown> : metrics-server no está instalado o el Pod
no tiene resources.requests (sin request no hay porcentaje).
### Verificaciones finales esperadas
Qué mirarResultado kubectl top nodes devuelve métricas kubectl get hpa TARGETS deja de ser
<unknown> durante la carga desiredReplicas >= 2 (hasta 5 con carga sostenida) rollout status el
Deployment pone las nuevas réplicas Ready después de la cargavuelve a 1 tras el cooldown de 5
min

devops-taskflow · módulo 03 · 14_lab_hpa_carga_simulada

