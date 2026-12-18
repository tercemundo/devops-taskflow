MÓDULO 03 · KUBERNETES

dry-run, validación, manifiestos y kubectl diff
Desafío · 04_lab_dryrun_y_manifiestos

Objetivo
Resolver el ejercicio dry-run, validación, manifiestos y kubectl diff del módulo 03. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-dryrun

Namespace

taskflow-dryrun

Imágenes

nginx:1.27-alpine

Consigna
1. Creá el namespace: kubectl create ns taskflow-dryrun
2. Probá kubectl create con --dry-run=client y --dry-run=server para el Deployment y el Service.
Comprobá que ninguno de los dos objetos persista.
3. Ejecutá kubectl apply con ambos dry-run sobre deployment.yaml y service.yaml. Compará la
salida client/server y observá defaulting y validación del apiserver.
4. Aplicá realmente ambos manifiestos, esperá el rollout y verificá 2 endpoints.
5. Ejecutá kubectl diff sin cambios (exit 0) y con una copia temporal del Deployment a 3 réplicas
(exit 1). Un código >1 indica error, no diferencias.
6. Restaurá/verificá el estado final de 2 réplicas sin modificar el YAML fuente.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
`kubectl create`: client dry-run versus server dry-run
### 2.1 Deployment sin persistir
kubectl -n taskflow-dryrun create deployment taskflow-web \
--image=nginx:1.27-alpine --replicas=2 \
--dry-run=client -o yaml > create-client-deployment.yaml
kubectl -n taskflow-dryrun create deployment taskflow-web \
--image=nginx:1.27-alpine --replicas=2 \
--dry-run=server -o yaml > create-server-deployment.yaml

### 2.2 Service sin persistir
kubectl -n taskflow-dryrun create service clusterip taskflow-web-svc \
--tcp=80:80 --dry-run=client -o yaml > create-client-service.yaml
kubectl -n taskflow-dryrun create service clusterip taskflow-web-svc \
--tcp=80:80 --dry-run=server -o yaml > create-server-service.yaml

Los cuatro archivos anteriores son salidas de demostración, no los manifiestos que se aplicarán
al final. En particular, el Service imperativo no reemplaza al service.yaml fuente, que ya contiene
el selector correcto.
Comprobación después de cada modo (o, como mínimo, al terminar ambos):
kubectl -n taskflow-dryrun get deployment taskflow-web --ignore-not-found
kubectl -n taskflow-dryrun get service taskflow-web-svc --ignore-not-found
# Ambas salidas deben quedar vacías.

Modo¿Necesita apiserver?¿Qué demuestra? --dry-run=client Sólo puede necesitar
descubrimiento/esquema según el comandoConstruye y valida localmente la solicitud; no envía la
mutación para persistirla --dry-run=server SíEl apiserver ejecuta validación, defaulting y la cadena
de admission aplicable, pero no persiste el objeto
Server dry-run no prueba que haya imágenes descargables, CPU suficiente, nodos admisibles o
que un Pod vaya a arrancar. Tampoco crea el objeto en etcd. Los webhooks de admission que
participan deben respetar la semántica de dry-run.

Validar los manifiestos fuente con `apply`
Repetí la prueba ahora con los archivos entregados:
kubectl apply -f deployment.yaml --dry-run=client -o yaml > apply-client-deployment.yaml
kubectl apply -f service.yaml --dry-run=client -o yaml > apply-client-service.yaml
kubectl apply -f deployment.yaml --dry-run=server -o yaml > apply-server-deployment.yaml
kubectl apply -f service.yaml --dry-run=server -o yaml > apply-server-service.yaml
kubectl -n taskflow-dryrun get deployment taskflow-web --ignore-not-found
kubectl -n taskflow-dryrun get service taskflow-web-svc --ignore-not-found
# Siguen sin existir.

Compará el resultado del Deployment. El servidor completa campos que el archivo fuente omitió,
por ejemplo:

grep -E 'progressDeadlineSeconds:|revisionHistoryLimit:|restartPolicy:|dnsPolicy:' \
apply-server-deployment.yaml

Valores habituales: progressDeadlineSeconds: 600 , revisionHistoryLimit: 10 , restartPolicy:
Always y dnsPolicy: ClusterFirst . La salida exacta depende de la versión y de la configuración
del clúster; esos campos visibles son evidencia de defaulting, mientras que una respuesta
exitosa del server dry-run evidencia que la solicitud pasó las validaciones y admission
configuradas.
Usar =client y =server explícitamente evita la ambigüedad del antiguo --dry-run booleano.

Aplicación real y verificación
kubectl apply -f deployment.yaml -f service.yaml
kubectl -n taskflow-dryrun rollout status deployment/taskflow-web --timeout=240s
kubectl -n taskflow-dryrun get deploy,pods -o wide
kubectl -n taskflow-dryrun get service,endpoints taskflow-web-svc

El Service debe reunir dos IPs ready. La propagación a Endpoints/EndpointSlice es asíncrona; si
acaba de terminar el rollout, reintentá con un timeout en lugar de asumir que aparecen en el
mismo instante.
kubectl -n taskflow-dryrun get endpointslice \
-l kubernetes.io/service-name=taskflow-web-svc

`kubectl diff`: diferencias y códigos de salida
kubectl diff compara el estado deseado del archivo con el objeto del clúster. No aplica el

cambio.
### 5.1 Sin cambios: exit 0
DIFF_RC=0
KUBECTL_EXTERNAL_DIFF= kubectl diff -f deployment.yaml -f service.yaml || DIFF_RC=$?
echo "exit=$DIFF_RC"
# 0

No debería mostrar diferencias. Vaciar KUBECTL_EXTERNAL_DIFF para esta comprobación evita que
un diff externo configurado en el entorno cambie el formato o el código esperado.
### 5.2 Cambio temporal a 3 réplicas: exit 1
Trabajá sobre una copia para no perder la referencia fuente:
sed 's/^ replicas: 2$/ replicas: 3/' deployment.yaml > deployment-3-replicas.yaml
grep '^ replicas:' deployment.yaml deployment-3-replicas.yaml
# deployment.yaml: 2; copia temporal: 3
DIFF_RC=0
KUBECTL_EXTERNAL_DIFF= kubectl diff -f deployment-3-replicas.yaml || DIFF_RC=$?
echo "exit=$DIFF_RC"
# 1: hay diferencias

El diff debe mostrar el cambio de replicas: 2 a replicas: 3 ; el clúster continúa con 2. Para dejar
explícita la reconciliación final:

kubectl apply -f deployment.yaml -f service.yaml
kubectl -n taskflow-dryrun rollout status deployment/taskflow-web --timeout=240s
kubectl -n taskflow-dryrun get deploy taskflow-web \
-o jsonpath='desired={.spec.replicas} ready={.status.readyReplicas}{"\n"}'
# desired=2 ready=2

CódigoSignificadoAcción correcta 0 No hay diferenciasNo hace falta aplicar 1 Hay
diferenciasRevisar el diff; no es un error de ejecución >1 Falló kubectl o el programa de diffLeer
stderr y corregir; no interpretarlo como “hay cambios”
Capturá $? inmediatamente o usá el patrón RC=0; comando || RC=$? . Con set -e , un exit 1 sin
protección terminaría el script aunque represente el resultado esperado “hay diferencias”.

Los manifiestos fuente son la referencia
Una exportación como:
kubectl -n taskflow-dryrun get deployment taskflow-web -o yaml > deployment-exportado.yaml

produce una fotografía del objeto vivo, no un manifiesto fuente limpio. Puede incluir:
.status y condiciones del controlador;
metadata.uid , resourceVersion , generation , creationTimestamp y managedFields ;

annotations de operaciones anteriores;
campos completados por defaulting y, en un Service, datos asignados por el clúster como
clusterIP .
No uses ese export como reemplazo automático de deployment.yaml ni de service.yaml . Aplicarlo
puede introducir ruido, campos innecesarios o conflictos. La referencia declarativa son los
manifiestos fuente revisados y versionados; el objeto exportado sirve para inspección o
diagnóstico. Si realmente necesitás reconstruir un manifiesto desde un recurso vivo, limpiá y
revisá conscientemente esos campos para tu versión de Kubernetes.

Respuesta ejecutable
Desde la raíz del repositorio:
bash 03/soluciones/04_lab_dryrun_y_manifiestos.answers.sh

La respuesta deja una baseline vacía de los dos objetos del lab, prueba ambos dry-run con create
y apply , comprueba que no persistan, aplica los YAML, espera rollout/endpoints, valida los códigos
0 y 1 de diff y termina con 2 réplicas listas.

Errores comunes
ProblemaCausaSolución Server dry-run dice que el namespace no existeEl servidor valida el
contexto realCrear taskflow-dryrun antes de la prueba “AlreadyExists” al usar create sin dryrun create no es una actualización idempotenteUsar apply para reconciliar o revisar el objeto
existente El Deployment aparece después del dry-runYa existía antes o se omitió --dry-run Vaciar
la baseline del lab y verificar con --ignore-not-found Se espera que server dry-run descargue la
imagenEl kubelet no participaHacer la aplicación real y observar rollout/Pods El script termina
cuando diff devuelve 1 set -e y el significado especial del códigoCapturar el código con
`...RC=$?` Se trata un código >1 como diferenciasConfusión de contrato de diff Corregir el error
mostrado en stderr Resultado de diff inesperado KUBECTL_EXTERNAL_DIFF o versión desalineada de

cliente/servidorVaciar esa variable para el lab y revisar kubectl version Endpoints vacíos recién
aplicadoPropagación asíncrona o selector incorrectoEsperar con timeout y comprobar app:
taskflow-web Se reaplica un get -o yaml completoSe confunde estado exportado con
fuenteMantener los YAML fuente como referencia

devops-taskflow · módulo 03 · 04_lab_dryrun_y_manifiestos

