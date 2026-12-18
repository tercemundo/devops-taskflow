MÓDULO 03 · KUBERNETES

StartupProbe, ReadinessProbe vs
LivenessProbe
Desafío · 02_lab_sondas_probes_y_recursos

Objetivo
Resolver el ejercicio StartupProbe, ReadinessProbe vs LivenessProbe del módulo 03. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-probes

Imágenes

python:3.12-slim

Consigna
1. Aplica: kubectl apply -f app-con-sondas.yaml
2. Observa como los Pods tardan ~15s en pasar a READY 1/1 gracias a startupProbe: kubectl -n
taskflow-probes get pods -w
3. Simula fallo de dependencia en un Pod (Readiness): kubectl -n taskflow-probes exec <pod-1> -touch /tmp/unhealthy Verifica que READY pasa a 0/1 y su IP desaparece de 'kubectl -n taskflowprobes get endpoints api-health-svc' SIN reiniciar el contenedor.
4. Simula bloqueo interno (Liveness): kubectl -n taskflow-probes exec <pod-2> -- touch
/tmp/deadlock Verifica en 'kubectl -n taskflow-probes get pods' como RESTARTS incrementa a 1.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — aplicar
kubectl apply -f app-con-sondas.yaml
kubectl -n taskflow-probes get all

Paso 2 — observar el arranque lento (startupProbe)
kubectl -n taskflow-probes get pods -w

NAME
api-health-demo-7d9f4c5b88-2xk9p
s)
api-health-demo-7d9f4c5b88-2xk9p

READY
0/1

STATUS
Running

RESTARTS
0

AGE
3s

← aún no READY (dura ~15

1/1

Running

0

17s

← pasó a READY

Ctrl+C y comprobá:
kubectl -n taskflow-probes get pods
kubectl -n taskflow-probes describe pod api-health-demo-7d9f4c5b88-xxxxx | sed -n
'/Conditions\|Events/,$p'

Verificá que el arranque lento no produzca reinicios:
kubectl -n taskflow-probes get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}
{.status.containerStatuses[0].restartCount}{"\n"}{end}'
# → restartCount 0 (en todos)

Prueba opcional: si quitás startupProbe , en esta app los Pods pueden pasar a Ready casi
inmediatamente, porque /health/live ya devuelve 200 durante el arranque. No corresponde
esperar un CrashLoopBackOff: el 503 inicial sólo existe en /health/startup . En una aplicación real
cuyo livenessProbe falle durante el arranque, quitar la sonda de startup sí podría provocar
reinicios.
Si agota todos sus intentos, startupProbe también hace que kubelet reinicie el contenedor; hasta
entonces impide que se ejecuten las sondas de readiness y liveness.

Paso 3 — Readiness: sacar un Pod del Service SIN reiniciarlo
POD1=$(kubectl -n taskflow-probes get pods -l app=api-health-demo -o
jsonpath='{.items[0].metadata.name}')
echo "Pod afectado: $POD1"
kubectl -n taskflow-probes get endpoints api-health-svc
# → 2 IPs

Simular fallo de dependencia:
kubectl -n taskflow-probes exec $POD1 -- touch /tmp/unhealthy

Observar en caliente (otra terminal):
kubectl -n taskflow-probes get pods -w

READY 0/1

← pasó de 1/1 a 0/1, STATUS sigue Running, RESTARTS sigue 0

Endpoints:
kubectl -n taskflow-probes get endpoints api-health-svc
# → sólo 1 IP (la del otro Pod); la del Pod roto desapareció

Y lo crucial — no reinició:
kubectl -n taskflow-probes get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}
{.status.containerStatuses[0].restartCount}{"\n"}{end}'
# → ambos en 0
kubectl -n taskflow-probes describe pod $POD1 | grep -A2 'Readiness'
# → Readiness probe failed: HTTP probe failed with statuscode: 503

La comprobación válida es que la IP del Pod pase de addresses a notReadyAddresses (o que su
endpoint tenga conditions.ready=false en EndpointSlice). Pedir / con curl no distinguiría los
backends: este handler devuelve 200 en esa ruta tanto en el Pod sano como en el que falla
readiness.
kubectl -n taskflow-probes get endpoints api-health-svc -o yaml
kubectl -n taskflow-probes get endpointslice -l kubernetes.io/service-name=api-health-svc

Recuperar (esperando la condición, no una cantidad fija de segundos):
kubectl -n taskflow-probes exec $POD1 -- rm -f /tmp/unhealthy
kubectl -n taskflow-probes wait --for=condition=Ready pod/$POD1 --timeout=60s
kubectl -n taskflow-probes get pods
# vuelve a 1/1
kubectl -n taskflow-probes get endpoints api-health-svc
# 2 IPs otra vez

La propagación al objeto Endpoints/EndpointSlice es asíncrona: si todavía no aparecen las 2 IPs,
hay que reintentar con un timeout en lugar de asumir que siempre tarda 5 s.

Paso 4 — Liveness: reiniciar el Pod por deadlock
POD2=$(kubectl -n taskflow-probes get pods -l app=api-health-demo -o
jsonpath='{.items[1].metadata.name}')
echo "Pod a bloquear: $POD2"
kubectl -n taskflow-probes exec $POD2 -- touch /tmp/deadlock

Observar:
kubectl -n taskflow-probes get pods -w

READY 1/1
READY 1/1

RESTARTS 0
RESTARTS 1

Comprobación definitiva:

← primer fallo
← tras 3 fallos × 5 s ≈ 15 s, K8s reinicia el contenedor

kubectl -n taskflow-probes get pods
# → RESTARTS = 1 (en el Pod que tocamos)
kubectl -n taskflow-probes describe pod $POD2 | sed -n '/Events/,$p'
#
Liveness probe failed: HTTP probe failed with statuscode: 500
#
Container ... failed liveness probe, will be restarted
# El containerID cambió (contenedor NUEVO, mismo Pod):
kubectl -n taskflow-probes get pod $POD2 -o
jsonpath='{.status.containerStatuses[0].containerID}'; echo
# Logs del contenedor ANTES del reinicio:
kubectl -n taskflow-probes logs $POD2 --previous | tail

Por qué se "cura": /tmp/deadlock vive en el filesystem del contenedor; al reiniciarse, el archivo
desaparece y la sonda vuelve a 200 . El servidor habilita allow_reuse_address para poder volver a
bindear el puerto 8000 en la misma red del Pod sin caer en Address already in use por
conexiones TCP del proceso anterior.

Tabla resumen (la respuesta a la consigna)
startupProbe readinessProbe livenessProbe Pregunta¿Ya terminó de arrancar?¿Puedo recibir
tráfico ahora?¿Está vivo o colgó? Ante el falloBloquea las otras; al agotar intentos reiniciaSaca
del ServiceReinicia el contenedor Corre mientrasHasta el primer éxito o agotar los
intentosToda la vida del PodToda la vida del Pod
Default initialDelay=0 initialDelay=0 initialDelay=0 Casos de usoArranque > 30 s, cargas
pesadasWarmup, dependencia caída, drainDeadlock, memory leak, GC colgado Demo del lab15 s
de 503 en /health/startup /tmp/unhealthy /tmp/deadlock

Regla práctica:
Si reiniciar ayuda → liveness .
Si reiniciar no arregla nada pero no debe recibir tráfico → readiness .
Si el proceso es lento en arrancar → startupProbe (y usá liveness acorde).

Errores comunes
ProblemaCausaSolución CrashLoopBackOff apenas arranca livenessProbe demasiado agresivo sin
startupProbe Sumá startupProbe o subí initialDelaySeconds / failureThreshold El Pod sale del
Service pero igual "está vivo"Fallo de readiness (comportamiento correcto)Es lo esperado; revisá
la dependencia que falló Los endpoints no cambianSonda y propagación asíncronasReintentá con
timeout y mirá describe (eventos de probe) exec falla con file not found El touch usa distinto
Pod/namespaceVerificá $POD1 y -n taskflow-probes El --previous no encuentra logsNo hubo
reinicioVerificá RESTARTS
devops-taskflow · módulo 03 · 02_lab_sondas_probes_y_recursos

