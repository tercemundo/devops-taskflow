MÓDULO 03 · KUBERNETES

taint NoSchedule y tolerations con scheduling
determinista
Desafío · 05_lab_taints_y_tolerations

Objetivo
Resolver el ejercicio taint NoSchedule y tolerations con scheduling determinista del módulo
03. El script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-taints

Namespace

taskflow-taints

Imágenes

nginx:1.27-alpine

Consigna
1. Verificá al menos 2 nodos sin la label node-role.kubernetes.io/control-plane.
2. Elegí un agent, marcalo con tf-lab/taints-target=true y creá el namespace taskflow-taints.
3. Aplicá deployments.yaml y verificá ambos Pods Running en ese nodo.
4. Aplicá: kubectl taint nodes <agent> tf-lab/dedicated=special:NoSchedule --overwrite
5. Observá que NoSchedule no expulsa los Pods activos. Borrá ambos Pods para forzar replanning:
el intolerante debe quedar Pending y el tolerante Running.
6. Quitá el taint, borrá el Pod Pending y verificá que su reemplazo quede Running.
7. No uses drain. El cleanup quitará únicamente la label y el taint del lab.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Por qué hace falta `nodeSelector` además de toleration
Una toleration permite que un Pod use un nodo con un taint coincidente, pero no lo atrae ni lo
obliga a ir allí. Para que la prueba no dependa de la distribución del scheduler, ambos
Deployments tienen:
nodeSelector:
tf-lab/taints-target: "true"

Sólo el target elegido recibe esa label. Así:
1. antes del taint, ambos Pods deben ir al mismo agent; 2. después del taint, el Pod sin toleration
no tiene otro nodo elegible; 3. el Pod con toleration sí puede replanificarse en ese mismo agent.
Si otros nodos conservan tf-lab/taints-target=true de una ejecución anterior, ejecutá primero el
cleanup: con más de un target la prueba deja de ser determinista.

Marcar un agent y aplicar antes del taint
kubectl get node "$TARGET"
kubectl label node "$TARGET" tf-lab/taints-target=true --overwrite
kubectl get nodes -L tf-lab/taints-target
kubectl create ns taskflow-taints
kubectl apply -f deployments.yaml
kubectl -n taskflow-taints rollout status deployment/web-sin-toleracion --timeout=240s
kubectl -n taskflow-taints rollout status deployment/web-con-toleracion --timeout=240s
kubectl -n taskflow-taints get pods -o wide

Los dos Pods deben estar Running , READY 1/1 y con NODE=$TARGET . El segundo template contiene:
tolerations:
- key: tf-lab/dedicated
operator: Equal
value: special
effect: NoSchedule

Con Equal deben coincidir key, value y effect. El primero no tiene toleration para ese taint.

Aplicar el taint y comprobar que no expulsa Pods activos
kubectl taint nodes "$TARGET" tf-lab/dedicated=special:NoSchedule --overwrite
kubectl get node "$TARGET" \
-o jsonpath='{range .spec.taints[*]}{.key}{"="}{.value}{":"}{.effect}{"\n"}{end}'
kubectl -n taskflow-taints get pods -o wide

Concepto clave: NoSchedule impide nuevas asignaciones de Pods que no toleran el taint, pero no
expulsa ni replanifica Pods que ya estaban activos. Por eso los dos Pods originales siguen
Running inmediatamente después del taint.
No hace falta drenar el nodo ni usar NoExecute para este ejercicio.

Borrar ambos Pods para forzar replanning
Guardá, si querés comparar, los UID antes de borrarlos:
kubectl -n taskflow-taints get pods \
-o custom-columns='POD:.metadata.name,UID:.metadata.uid,NODE:.spec.nodeName'
kubectl -n taskflow-taints delete pod \
-l 'app in (web-sin-toleracion,web-con-toleracion)' \
--wait=true --timeout=120s

Los Deployments crean reemplazos. Esperá al tolerante y observá ambos:
kubectl -n taskflow-taints wait --for=condition=Ready \
pod -l app=web-con-toleracion --timeout=240s
kubectl -n taskflow-taints get pods -o wide

Resultado esperado:
Pod nuevoFase/estadoNodoMotivo web-sin-toleracion-... Pending , sin nodo <none> Su único nodo
permitido por nodeSelector tiene un taint que no tolera web-con-toleracion-... Running ,
1/1 $TARGET La toleration coincide con el taint
Diagnóstico del Pending :
PENDING="$(kubectl -n taskflow-taints get pods \
-l app=web-sin-toleracion --sort-by=.metadata.name \
-o jsonpath='{.items[0].metadata.name}')"
kubectl -n taskflow-taints get pod "$PENDING" \
-o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].reason}{"\n"}{.status.conditions[?
(@.type=="PodScheduled")].message}{"\n"}'
kubectl -n taskflow-taints describe pod "$PENDING" | sed -n '/Events/,$p'

Debe informar Unschedulable y, entre las razones, el taint tf-lab/dedicated=special:NoSchedule .
No uses rollout status sobre el Deployment intolerante sin un timeout: no podrá completar
mientras dure esta situación.

Quitar el taint y recuperar al intolerante
kubectl taint nodes "$TARGET" tf-lab/dedicated:NoSchedulekubectl -n taskflow-taints delete pod "$PENDING" --wait=true --timeout=120s
kubectl -n taskflow-taints wait --for=condition=Ready \
pod -l app=web-sin-toleracion --timeout=240s
kubectl -n taskflow-taints get pods -o wide

El scheduler reintenta Pods no programables según su backoff, pero borrar el Pending en el lab
fuerza un reemplazo inmediato y una comprobación clara. El reemplazo debe quedar Running en
$TARGET ; el Pod tolerante debe seguir activo, sin necesidad de recrearlo.
Estado final antes del cleanup:
ambos Deployments con una réplica Running y Ready en el target;
ningún taint tf-lab/dedicated:NoSchedule en el target;
la label tf-lab/taints-target=true todavía presente para identificar qué debe limpiar el script.

Diferencias entre los efectos
EffectPods nuevos sin tolerationPods que ya estaban activos NoSchedule No se asignan al nodoNo
se expulsan PreferNoSchedule El scheduler intenta evitar el nodo, pero es una preferencia
blandaNo se expulsan NoExecute No se asignanEl controlador de taints expulsa los que no toleran
el taint; tolerationSeconds puede limitar cuánto tiempo se permite quedarse
No reemplaces NoSchedule por PreferNoSchedule en esta prueba: al existir un único nodo
compatible con el nodeSelector , una preferencia blanda podría permitir igualmente la asignación
del Pod intolerante. NoExecute cambiaría el experimento porque sí puede expulsar los Pods
activos.

Respuesta ejecutable
Desde la raíz del repositorio:
bash 03/soluciones/05_lab_taints_y_tolerations.answers.sh

La respuesta exige dos agents, selecciona un único target, verifica el estado inicial, conserva
evidencia de los UID antes/después, borra exactamente los dos Pods originales, espera
Pending/Unschedulable y Running , quita el taint y deja ambos Deployments sanos. No drena nodos
ni elimina labels/taints ajenos.

Errores comunes
ProblemaCausaSolución found 0 agents o sólo aparece el control-planeEl clúster no cumple el
requisitoUsar un clúster con al menos 2 nodos sin la label de control-plane Ambos Pods quedan
Pending desde el inicioFalta la label, el target no está Ready /es programable, faltan recursos o hay
otros taintsRevisar get/describe node , describe pod y eventos El intolerante se programa en otro
nodoOtro nodo tiene tf-lab/taints-target=true Limpiar la marca anterior y dejar un único target El
tolerante también queda Pending Key/value/effect no coinciden, hay otro taint o admission alteró el
templateComparar el taint con la toleration y revisar todos los eventos Se espera expulsión al
aplicar NoSchedule Confusión con NoExecute Borrar los Pods para observar el scheduling de los
reemplazos El intolerante queda Running después del taintEs el Pod antiguo, todavía no se forzó
replanningComprobar UID y borrar los dos Pods originales Se usó Exists y no coincide el
value Equal exige key/value/effectMantener operator: Equal , value: special , effect: NoSchedule
Se cree que toleration equivale a afinidadUna toleration sólo habilitaConservar el nodeSelector del
lab El Pending tarda en recuperarseBackoff del schedulerPara el lab, borrar el Pending después de
quitar el taint El cleanup modifica demasiadoBorrar todas las labels/taints o drenar sería
destructivoUsar el cleanup incluido: quita sólo la marca y el taint exacto del lab

devops-taskflow · módulo 03 · 05_lab_taints_y_tolerations

