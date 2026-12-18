MÓDULO 03 · KUBERNETES

Fases del Pod, restartPolicy,
CrashLoopBackOff y logs previos
Desafío · 11_lab_ciclo_de_vida_pod

Objetivo
Resolver el ejercicio Fases del Pod, restartPolicy, CrashLoopBackOff y logs previos del
módulo 03. El script generador deja el escenario armado; la tarea es completar la consigna y
verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-lifecycle

Namespace

taskflow-lifecycle

Imágenes

busybox:1.36

Consigna
1. Crea el namespace: kubectl apply -f ns-pods.yaml
2. Lanzá los tres Pods y mirá sus fases: kubectl apply -f pod-exito.yaml -f pod-fallo.yaml -f podcrasheo.yaml kubectl -n taskflow-lifecycle get pod -w
3. Explicá la fase de cada uno: pod-exito -> Succeeded, pod-fallo -> Failed, pod-crasheo ->
CrashLoopBackOff (con restartPolicy: Always).
4. Mirá los logs de cada caso: kubectl -n taskflow-lifecycle logs pod-exito kubectl -n taskflowlifecycle logs pod-fallo kubectl -n taskflow-lifecycle logs pod-crasheo
5. Contá los reinicios y mirá el último estado: kubectl -n taskflow-lifecycle get pod pod-crasheo
kubectl -n taskflow-lifecycle describe pod pod-crasheo | grep -A6 'Last State'
6. Recuperá la salida del intento anterior: kubectl -n taskflow-lifecycle logs pod-crasheo --previous
7. restartPolicy es inmutable en un Pod existente: copiá pod-fallo.yaml a pod-fallo-always.yaml,
cambiá restartPolicy a Always, borrá pod-fallo y aplicá el nuevo para ver cómo el mismo error deja
de ser Failed y pasa a reiniciarse.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Namespace y lanzamiento
kubectl apply -f ns-pods.yaml
kubectl apply -f pod-exito.yaml -f pod-fallo.yaml -f pod-crasheo.yaml
kubectl -n taskflow-lifecycle get pod -w

Con -w ves las fases cambiar en vivo: Pending → Running → Succeeded/Failed , y en pod-crasheo la
típica danza Running → Error → CrashLoopBackOff → Running… .

Fase final de cada caso
kubectl -n taskflow-lifecycle get pod

NAME
pod-crasheo
pod-exito
pod-fallo

READY
0/1
0/1
0/1

STATUS
RESTARTS
CrashLoopBackOff
3
Succeeded
0
Failed
0

AGE
...
...
...

Succeeded : el proceso terminó con código 0 y, con Never , no se

reintenta. Es el estado final de una tarea bien hecha.
Failed : terminó con código distinto de 0 y con Never : también es

final, sin reinicios.
CrashLoopBackOff : con Always , el kubelet reintenta con un back-off

creciente (10 s, 20 s, 40 s… hasta 5 min). La fase Running que llega a verse es sólo el instante
entre intento e intento.
kubectl -n taskflow-lifecycle get pod pod-crasheo
# RESTARTS va subiendo: 1, 2, 3…
kubectl -n taskflow-lifecycle describe pod pod-crasheo | grep -A4 'Last State'
# Last State: Terminated
#
Reason: Error
#
Exit Code: 1

Last State cuenta por qué terminó el intento anterior; Restart Count cuántos intentos se

llevaron.

Logs de cada caso
kubectl -n taskflow-lifecycle logs pod-exito
# arranque OK
# termine sin errores
kubectl -n taskflow-lifecycle logs pod-fallo
# error simulado
(va por stderr, pero igual queda en los logs)
kubectl -n taskflow-lifecycle logs pod-crasheo
# arranque fragil

Los logs son del contenedor actual: mientras el back-off espera, el contenedor está caído y
logs devuelve lo último que alcanzó a imprimir.

El intento anterior: `logs --previous`
kubectl -n taskflow-lifecycle logs pod-crasheo --previous

Devuelve la salida del contenedor previo al último reinicio: es la forma de ver qué imprimió el
intento que falló, sin esperar a que el siguiente también falle. Requiere que haya existido un
intento anterior (por eso sirve con Always , no con un Pod recién creado).

`restartPolicy` es inmutable en un Pod existente
sed 's/name: pod-fallo$/name: pod-fallo-always/; s/restartPolicy: Never/restartPolicy: Always/' \
pod-fallo.yaml > pod-fallo-always.yaml
kubectl -n taskflow-lifecycle delete pod pod-fallo
kubectl apply -f pod-fallo-always.yaml
kubectl -n taskflow-lifecycle get pod -w

Mismo comando, misma falla: ahora con Always el Pod no termina en Failed — reintenta
indefinidamente ( CrashLoopBackOff con reinicios crecientes). El error es idéntico; lo que cambia es
la política del kubelet.
Para cambiar la política de un Pod existente hay que borrarlo y recrearlo (el campo es inmutable
en el spec de un Pod; en un Deployment sí se actualiza el template y los Pods nuevos nacen con la
política nueva).
### Verificaciones finales esperadas
Qué mirarResultado pod-exito Succeeded , logs con la salida final pod-fallo Failed , logs con el
error pod-crasheo CrashLoopBackOff , RESTARTS >= 2 describe de pod-crasheo Last State: Reason:
Error logs pod-crasheo --previous devuelve salida del intento previo pod-fallo-always reinicios
>= 1 y no queda en Failed

devops-taskflow · módulo 03 · 11_lab_ciclo_de_vida_pod

