MÓDULO 03 · KUBERNETES

DaemonSet: un agente por nodo con
hostPath, downward API y tolerations
Desafío · 16_lab_daemonset_agente_por_nodo

Objetivo
Resolver el ejercicio DaemonSet: un agente por nodo con hostPath, downward API y
tolerations del módulo 03. El script generador deja el escenario armado; la tarea es completar la
consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-daemonset

Namespace

taskflow-daemonset

Imágenes

busybox:1.36

Consigna
1. Listá los nodos del clúster: kubectl get nodes
2. Crea namespace y DaemonSet: kubectl apply -f ns.yaml -f daemonset.yaml
3. Verificá que hay UN Pod por nodo (y que coincide con la cantidad de nodos): kubectl -n
taskflow-daemonset get ds kubectl -n taskflow-daemonset get pod -o wide
4. Mirá el downward API en acción: la IP del host y el nombre del nodo están en el env: kubectl -n
taskflow-daemonset get pod -o jsonpath='{range .items[*]}{.metadata.name}{\" node=\"}
{.spec.nodeName}{\"\\n\"}{end}'
5. Mirá el archivo hostPath creado en el nodo (desde dentro del Pod): kubectl -n taskflowdaemonset exec <pod> -- tail -3 /var/log/taskflow-agent/heartbeat.log
6. Y comprobá que es el MISMO archivo en el host del nodo: docker exec <nodo> tail -3
/var/log/taskflow-agent/heartbeat.log
7. Etiquetá un nodo y comprobá que el DaemonSet lo sigue cubriendo (no depende de
nodeSelector, cubre todos los nodos): kubectl label node <nodo> area=lab --overwrite
8. Agregá un nodo nuevo al clúster (o imaginá hacerlo) y observá que el DaemonSet crea el Pod
automáticamente en él. Por último, borrá el DaemonSet: kubectl -n taskflow-daemonset delete ds
log-agent (los Pods se eliminan con él, y el archivo en el nodo queda como evidencia).
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Aplicar y esperar un Pod por nodo
kubectl apply -f ns.yaml -f daemonset.yaml
kubectl -n taskflow-daemonset get ds

NAME
log-agent

DESIRED
3

CURRENT
3

READY
3

NODE-SELECTOR
<none>

AGE
…

DESIRED = cantidad de nodos: el DaemonSet controller garantiza un Pod en cada nodo (y sólo en
uno). Si agregás un nodo al clúster, DESIRED sube y el controller crea el Pod nuevo
automáticamente.
kubectl -n taskflow-daemonset get pod -o wide

Un Pod exactamente por nodo
kubectl -n taskflow-daemonset get pod \
-o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.nodeName}{"\n"}{end}'

Un Pod por nodo, con nombre generado aleatoriamente (el DaemonSet no da identidad fija: eso es
cosa de los StatefulSets).

downward API en acción
kubectl -n taskflow-daemonset exec <pod> -- printenv NODE_NAME POD_IP
# k3d-tf-lab-agent-0
# 172.22.0.4

El valor no está en el manifiesto: lo inyecta el kubelet desde valueFrom.fieldRef
( spec.nodeName y status.hostIP ) al crear el Pod. Es la forma de que un contenedor sepa dónde
está corriendo sin hardcodear nada.

hostPath: el mismo archivo en el Pod y en el nodo
kubectl -n taskflow-daemonset exec <pod> -- \
tail -3 /var/log/taskflow-agent/heartbeat.log
# 2026-…+00:00 agente=k3d-tf-lab-agent-0 hostIP=172.22.0.6 heartbeat

Y desde el host (nodo k3d):
docker exec k3d-tf-lab-agent-0 tail -3 /var/log/taskflow-agent/heartbeat.log
# idéntica salida

El directorio vive en el nodo: el Pod lo monta desde ahí. Si el Pod muere, el archivo sigue ahí
(evidencia forense). Si querés persistencia entre Pods, ese es el camino; la contra es que el archivo
queda atado al nodo.

Etiquetar un nodo no cambia la cobertura
kubectl label node <nodo> area=lab --overwrite
kubectl -n taskflow-daemonset get ds
# DESIRED sigue siendo = cantidad de nodos

Sin nodeSelector ni affinity , el DaemonSet cubre todos los nodos independientemente de sus
etiquetas. Para filtrar nodos habría que agregar nodeSelector / affinity al template.

Borrar el DaemonSet
kubectl -n taskflow-daemonset delete ds log-agent
kubectl -n taskflow-daemonset get pod
# (vacío)
docker exec <nodo> ls /var/log/taskflow-agent/
# heartbeat.log
<- el archivo queda como evidencia

Los Pods se eliminan con el DaemonSet; el directorio hostPath **permanece en el nodo** (el
cleanup lo borra explícitamente).
### Verificaciones finales esperadas
Qué mirarResultado get ds DESIRED = cantidad de nodos get pod -o wide un Pod en cada nodo,
nodos distintos printenv NODE_NAME coincide con spec.nodeName (downward API) tail del heartbeat
en el Pod y en el hostmismo archivo, mismo contenido label node la cobertura no cambia delete
ds Pods desaparecen, archivo en el nodo queda

devops-taskflow · módulo 03 · 16_lab_daemonset_agente_por_nodo

