MÓDULO 03 · KUBERNETES

nodeSelector, topologySpreadConstraints y
drain selectivo
Desafío · 07_lab_nodes_affinity_y_drain

Objetivo
Resolver el ejercicio nodeSelector, topologySpreadConstraints y drain selectivo del módulo
03. El script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-nodes

Namespace

taskflow-nodes

Imágenes

nginx:1.27-alpine

Consigna
1. Identifica dos agents Ready y schedulable. No uses control-plane ni nodos cordoned.
2. Define NODE_A y NODE_B; etiqueta ambos con tf-lab/worker=true y solo A con tflab/pin=target.
3. Crea el namespace taskflow-nodes y aplica web-pin.yaml y web-spread.yaml.
4. Verifica web-pin solo en A (2 Pods) y web-spread 2/2 entre A y B.
5. Mueve tf-lab/pin=target de A a B y drena A usando exclusivamente --podselector=lab=taskflow-nodes, sin expulsar cargas ajenas.
6. Verifica web-pin 2/2 en B y que no queden Pods activos del lab en A; luego uncordon A.
7. Compara UID: un drain recrea los Pods controlados; no mueve el mismo Pod entre nodos.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Elegir dos agents sanos y schedulable
Listar los nodos que no tienen rol control-plane/master:
kubectl get nodes \
-l '!node-role.kubernetes.io/control-plane,!node-role.kubernetes.io/master' \
-o custom-columns='NAME:.metadata.name,READY:.status.conditions[?
(@.type=="Ready")].status,UNSCHEDULABLE:.spec.unschedulable,TAINT_EFFECTS:.spec.taints[*].effect'

En algunas distribuciones los agents aparecen con ROLES=<none> ; por eso la clasificación no
depende de una label de rol agent . Elegir dos nodos con:
condición Ready=True ;
.spec.unschedulable vacío o false ;

sin taints NoSchedule ni NoExecute ;
labels kubernetes.io/hostname presentes y diferentes.
NODE_A=<nombre-del-primer-agent>
NODE_B=<nombre-del-segundo-agent>
kubectl get node "$NODE_A" "$NODE_B" \
-o customcolumns='NAME:.metadata.name,HOSTNAME:.metadata.labels.kubernetes\.io/hostname,UNSCHEDULABLE:.spe
c.unschedulable'

Si un agent ya está cordoned, no comenzar. Puede ser mantenimiento de otra persona. Este
lab no debe adoptar ese nodo ni revertir un cordon que no creó. La respuesta ejecutable aborta
durante el preflight, antes de crear labels o recursos, si detecta agents cordoned.
También conviene confirmar que no haya labels tf-lab/* de una ejecución anterior en otros
nodos. La respuesta automática las detecta y pide ejecutar el cleanup en lugar de borrarlas sin
confirmación.

Etiquetar sólo A y B, crear namespace y aplicar
kubectl label node "$NODE_A" tf-lab/worker=true --overwrite
kubectl label node "$NODE_B" tf-lab/worker=true --overwrite
kubectl label node "$NODE_A" tf-lab/pin=target --overwrite
kubectl create ns taskflow-nodes
kubectl apply -f web-pin.yaml
kubectl apply -f web-spread.yaml
kubectl -n taskflow-nodes rollout status deployment/web-pin --timeout=300s
kubectl -n taskflow-nodes rollout status deployment/web-spread --timeout=300s

No se etiqueta el control-plane ni ningún otro worker. En una repetición de la respuesta automática
se quita tf-lab/pin de B antes de comenzar, para volver a la baseline “pin sólo en A”.

Verificar pin en A y spread 2/2 sin contar `Terminating`
Durante rollouts y drains puede convivir un Pod viejo Terminating con su reemplazo. Para observar
y contar sólo objetos activos, este filtro go-template excluye cualquier Pod con
metadata.deletionTimestamp :

ACTIVE_PODS='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\t"}}
{{with .spec.nodeName}}{{.}}{{end}}{{"\t"}}{{.metadata.uid}}{{"\t"}}{{.status.phase}}{{"\n"}}
{{end}}{{end}}'
kubectl -n taskflow-nodes get pods -l lab=taskflow-nodes \
-o go-template="$ACTIVE_PODS"

Las columnas son NAME , NODE , UID y PHASE . Un Pod Pending todavía puede tener NODE vacío.
Función de conteo basada en ese mismo filtro:
count_on_node() {
local selector="$1" node="$2"
kubectl -n taskflow-nodes get pods -l "$selector" \
-o go-template="$ACTIVE_PODS" \
| awk -F '\t' -v node="$node" '$2 == node {n++} END {print n + 0}'
}
printf 'pin en A: %s\n'
"$(count_on_node app=web-pin "$NODE_A")"
# 2
printf 'pin en B: %s\n'
"$(count_on_node app=web-pin "$NODE_B")"
# 0
printf 'spread en A: %s\n' "$(count_on_node app=web-spread "$NODE_A")" # 2
printf 'spread en B: %s\n' "$(count_on_node app=web-spread "$NODE_B")" # 2

La respuesta ejecutable además comprueba el total activo ( 2 para pin y 4 para spread), de modo
que Pods en un tercer nodo o duplicados no pasen desapercibidos.
Guardar los UID de los dos Pods pin antes del drain:
PIN_UIDS_BEFORE="$(kubectl -n taskflow-nodes get pods -l app=web-pin \
-o go-template="$ACTIVE_PODS" \
| awk -F '\t' -v node="$NODE_A" '$2 == node {print $3}' | sort -u)"
printf '%s\n' "$PIN_UIDS_BEFORE"

Mover la label pin de A a B
kubectl label node "$NODE_A" tf-lab/pinkubectl label node "$NODE_B" tf-lab/pin=target --overwrite

Cambiar una label de nodo no desaloja los Pods que ya estaban corriendo allí. nodeSelector
participa al programar Pods nuevos; los dos Pods pin existentes siguen temporalmente en A. Sus
reemplazos, cuando sean necesarios, sólo podrán programarse en B porque ahora es el único nodo
con tf-lab/pin=target .

Drain selectivo de A
Ejecutar exactamente este alcance:
kubectl drain "$NODE_A" \
--pod-selector='lab=taskflow-nodes' \
--ignore-daemonsets \
--delete-emptydir-data \
--force \
--grace-period=5 \
--timeout=120s

Significado de las opciones:
OpciónFunción en este lab --pod-selector=lab=taskflow-nodes Limita la selección a los Pods de
los dos Deployments del lab --ignore-daemonsets No intenta desalojar DaemonSets; no significa

que borre sus Pods --delete-emptydir-data Permite continuar aunque un Pod seleccionado use
emptyDir , asumiendo pérdida de esos datos --force Permite procesar incluso Pods seleccionados
sin controlador; los de este lab sí tienen Deployment/ReplicaSet --grace-period=5 Concede cinco
segundos de terminación ordenada --timeout=120s Acota la espera del comando
drain primero marca A como unschedulable y después desaloja los Pods seleccionados. Los Pods
de otras aplicaciones, que no tienen lab=taskflow-nodes , no se expulsan. Como consecuencia,
este comando selectivo no deja necesariamente vacío el nodo: esa es justamente la diferencia
con un drain administrativo completo.

Comprobar el resultado antes de `uncordon`
Esperar el Deployment pin y repetir los conteos activos:
kubectl -n taskflow-nodes rollout status deployment/web-pin --timeout=240s
printf 'pin en A: %s\n' "$(count_on_node app=web-pin "$NODE_A")" # 0
printf 'pin en B: %s\n' "$(count_on_node app=web-pin "$NODE_B")" # 2
printf 'Pods activos del lab en A: %s\n' \
"$(count_on_node lab=taskflow-nodes "$NODE_A")"
# 0
kubectl -n taskflow-nodes get pods -l lab=taskflow-nodes \
-o go-template="$ACTIVE_PODS"

No hacer rollout status de web-spread como requisito en este punto. Mientras A está cordoned,
sus reemplazos pueden quedar Pending : programar más réplicas en B podría violar maxSkew: 1
con DoNotSchedule . Esto no impide verificar el objetivo principal: pin tiene dos réplicas en B y no
quedan Pods activos del lab en A.
Comparar UID para demostrar la recreación:
PIN_UIDS_AFTER="$(kubectl -n taskflow-nodes get pods -l app=web-pin \
-o go-template="$ACTIVE_PODS" \
| awk -F '\t' -v node="$NODE_B" '$2 == node {print $3}' | sort -u)"
printf 'Antes:\n%s\nAhora:\n%s\n' "$PIN_UIDS_BEFORE" "$PIN_UIDS_AFTER"
comm -12 \
<(printf '%s\n' "$PIN_UIDS_BEFORE" | sort -u) \
<(printf '%s\n' "$PIN_UIDS_AFTER" | sort -u)
# Salida vacía: ningún UID viejo sobrevive como Pod activo en B.

El ReplicaSet crea Pods nuevos en B. Kubernetes no migra el mismo objeto Pod: cambia el UID,
normalmente cambia el nombre y la IP, y el Pod viejo es eliminado.
Finalmente, devolver A a schedulable:
kubectl uncordon "$NODE_A"
kubectl get node "$NODE_A" \
-o jsonpath='{.spec.unschedulable}{"\n"}'

# vacío o false

Después del uncordon, los Pods Pending de web-spread pueden programarse en A. Eso no
contradice la verificación anterior, realizada mientras A estaba cordoned. Topology spread
tampoco reubica automáticamente Pods que ya están Running .

Conceptos clave
### cordon vs drain

OperaciónMarca unschedulableDesaloja Pods existentes kubectl cordon NODE SíNo kubectl drain
NODE SíSí, según sus filtros y opciones kubectl uncordon NODE La quitaNo recrea ni reubica Pods
### nodeSelector
Es la forma más simple de afinidad obligatoria: exige igualdad exacta entre pares clave/valor del
Pod y del nodo. En este ejercicio no hace falta nodeAffinity . Ni nodeSelector ni nodeAffinity
desalojan Pods cuando cambian las labels de un nodo; se evalúan al programar.
### topologySpreadConstraints
maxSkew: 1
topologyKey: kubernetes.io/hostname
whenUnsatisfiable: DoNotSchedule
matchLabelKeys:
- pod-template-hash

Dominio: cada valor de kubernetes.io/hostname representa un nodo.
maxSkew: 1 : la diferencia permitida entre dominios elegibles es como máximo

una réplica, según el cálculo del scheduler.
DoNotSchedule : si no hay ubicación que respete la restricción, el Pod queda
Pending ; no se relaja la regla.
matchLabelKeys: pod-template-hash : cada ReplicaSet calcula el spread de su propia

revisión. Sin esta key, los Pods de una revisión anterior pueden participar del cálculo durante un
rolling update y dejar una distribución desigual cuando se eliminan.
No es un rebalancer: actúa al programar, no mueve réplicas que ya corren.
### Drain y recreación
drain no “mueve” procesos ni objetos. Desaloja el Pod seleccionado; el Deployment, mediante su
ReplicaSet, repone el número deseado creando otro Pod en un nodo apto. La comparación de UID
es la prueba directa.

Respuesta ejecutable
bash 03/soluciones/07_lab_nodes_affinity_y_drain.answers.sh

La respuesta:
1. ejecuta el setup si faltan YAML; 2. valida agents antes de modificar nada; 3. elige NODE_A y
NODE_B ordenadamente; 4. guarda en /tmp/lab-k8s-nodes qué nodos seleccionó; 5. aplica y
verifica las distribuciones iniciales; 6. mueve el pin y ejecuta el drain con el selector obligatorio; 7.
comprueba pin en B, ausencia de Pods activos del lab en A y UID nuevos; 8. hace uncordon de A.
Si una ejecución se interrumpe mientras A está cordoned, su mecanismo de salida intenta
revertirlo. También deja un marcador local para que el cleanup pueda restaurar específicamente
ese nodo sin adivinar ni tocar cordons ajenos.

Errores comunes
ProblemaCausaSolución Todos los Pods quedan Pending al inicioFaltan labels o se etiquetó otro
nodoRevisar tf-lab/pin y tf-lab/worker en A/B web-spread no queda 2/2Hay un tercer nodo con

la label worker o faltan dominios hostnameQuitar marcas viejas con el cleanup y validar A/B Un
agent estaba cordonedPuede ser mantenimiento ajenoNo comenzar ni hacer uncordon; consultar
al responsable El drain expulsa cargas ajenasSe omitió o cambió --pod-selector Usar exactamente
lab=taskflow-nodes Parece que hay más réplicasSe contaron Pods viejos Terminating Usar el gotemplate que excluye deletionTimestamp web-spread tiene reemplazos Pending durante el
drain DoNotSchedule protege maxSkew=1 mientras A no es elegibleEs esperable; verificar pin y luego
hacer uncordon A Se esperaba conservar el mismo UIDUn drain no migra PodsComparar UID: el
controlador crea reemplazos

devops-taskflow · módulo 03 · 07_lab_nodes_affinity_y_drain

