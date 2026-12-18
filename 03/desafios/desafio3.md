MÓDULO 03 · KUBERNETES

ConfigMaps, Secrets e Inyeccion de
Variables/Archivos
Desafío · 03_lab_configmaps_secrets_y_volumenes

Objetivo
Resolver el ejercicio ConfigMaps, Secrets e Inyeccion de Variables/Archivos del módulo 03.
El script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-k8s-config-secrets

Imágenes

busybox:1.36

Consigna
1. Crea el namespace: kubectl create ns taskflow-cfg
2. Crea el Secret de MariaDB de forma imperativa (sin guardarlo en YAML plano): kubectl -n
taskflow-cfg create secret generic mariadb-secret --from-literal=password='S3cr3tP@ss2026'
3. Aplica configmap-app.yaml y pod-consumer.yaml.
4. Revisa los logs del Pod para verificar las variables inyectadas y el archivo montado: kubectl -n
taskflow-cfg logs taskflow-env-demo
5. Modifica 'pool_size = 50' en el ConfigMap, espera ~60s y comprueba dentro del Pod que
/etc/taskflow/app.ini se actualiza en caliente sin reiniciar el Pod.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — namespace
kubectl create ns taskflow-cfg
kubectl get ns taskflow-cfg

Paso 2 — Secret de forma **imperativa** (sin YAML en claro)
kubectl -n taskflow-cfg create secret generic mariadb-secret \
--from-literal=password='S3cr3tP@ss2026'

El objetivo de la consigna es que no quede la contraseña en un archivo trackeado
en el repo.

Verificación:
kubectl -n taskflow-cfg get secret mariadb-secret
kubectl -n taskflow-cfg describe secret mariadb-secret
# Data → password: 14 bytes (muestra la clave y el tamaño, no el valor)

No hace falta decodificar ni imprimir el valor. El .answers.sh comprueba la inyección correcta sin
exponer la contraseña en su salida.
Errores típicos acá:
# Si el namespace no existe: Error from server (NotFound): namespaces "taskflow-cfg" not found
# Si ya existe:
Error from server (AlreadyExists): secrets "mariadb-secret" exists
#
→ kubectl -n taskflow-cfg delete secret mariadb-secret

Paso 3 — aplicar ConfigMap y Pod
kubectl apply -f configmap-app.yaml
kubectl apply -f pod-consumer.yaml
kubectl -n taskflow-cfg get cm,pod
kubectl -n taskflow-cfg describe cm taskflow-config

Esperar a 1/1 :
kubectl -n taskflow-cfg wait --for=condition=Ready pod/taskflow-env-demo --timeout=120s
kubectl -n taskflow-cfg get pod taskflow-env-demo

Paso 4 — verificar las 3 formas de consumo
### 5.1 — Variables de entorno ( envFrom + env )
kubectl -n taskflow-cfg logs taskflow-env-demo | head -40

Buscá en la salida:

APP_ENV=production
← desde configMapRef (envFrom, inyecta TODAS las keys)
AUDIT_URL=http://audit-worker:8001
DB_PASSWORD=S3cr3tP@ss2026
← desde secretKeyRef (sólo la key 'password')
...

Comprobación punto por punto:
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv APP_ENV
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv AUDIT_URL
worker:8001
kubectl -n taskflow-cfg exec taskflow-env-demo -- \
sh -c 'test "$DB_PASSWORD" = "S3cr3tP@ss2026"' \
&& echo 'DB_PASSWORD correcta (sin mostrar el valor)'

# production
# http://audit-

### 5.2 — Archivo montado ( volumeMounts )
kubectl -n taskflow-cfg exec taskflow-env-demo -- cat /etc/taskflow/app.ini

[database]
pool_size = 15
timeout = 30

kubectl -n taskflow-cfg exec taskflow-env-demo -- ls -l /etc/taskflow/
# → lrwxrwxrwx ... app.ini -> ..data/app.ini
# Es el mecanismo de escritura atómica del volumen ConfigMap, NO subPath.

El items: del YAML sólo monta la key app.ini , por eso en el directorio montado no aparecen
APP_ENV ni AUDIT_URL .
Con la validación clásica, envFrom inyecta keys como APP_ENV y AUDIT_URL , pero omite nombres
como app.ini y registra un evento. Versiones con validación relajada de variables pueden aceptar
también app.ini ; no conviene depender de esa key como variable. El montaje selectivo mediante
items funciona igual en ambos casos.

Paso 5 — recarga en caliente del ConfigMap
# Editá pool_size de 15 a 50
kubectl -n taskflow-cfg patch configmap taskflow-config --type merge \
-p '{"data":{"app.ini":"[database]\npool_size = 50\ntimeout = 30\n"}}'

(Alternativa interactiva: kubectl -n taskflow-cfg edit cm taskflow-config )
Esperar la sincronización del kubelet y de la caché con polling (puede superar 60 s; acá le damos
hasta 180 s):
for i in $(seq 1 36); do
if kubectl -n taskflow-cfg exec taskflow-env-demo -- \
cat /etc/taskflow/app.ini | grep -q '^pool_size = 50$'; then
break
fi
sleep 5
done
kubectl -n taskflow-cfg exec taskflow-env-demo -- cat /etc/taskflow/app.ini

[database]
pool_size = 50
timeout = 30

←

✅ cambió sin reiniciar el Pod

Confirmá que no se reinició nada:
kubectl -n taskflow-cfg get pod taskflow-env-demo \
-o jsonpath='{range .status.containerStatuses[*]}restarts={{.restartCount}} started=
{{.state.running.startedAt}}{"\n"}{end}'

###

⚠️ El concepto clave del lab

Forma de consumo¿Se actualiza en caliente? Archivo montado ( volumes + volumeMounts )Sí, tras
la sincronización del volumen Variable de entorno ( env / envFrom )No. El contenedor se creó con
ese valor; cambia sólo al recrear el Pod
Demostración de la fila 2:
kubectl -n taskflow-cfg patch configmap taskflow-config --type merge -p '{"data":
{"APP_ENV":"staging"}}'
kubectl -n taskflow-cfg get cm taskflow-config -o jsonpath='{.data.APP_ENV}'; echo
# → staging (la API ya tiene el valor nuevo)
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv APP_ENV
# → sigue "production"
← env NO se refresca
# Es un Pod bare: no hay controlador que lo recree. Hay que borrarlo Y reaplicarlo.
kubectl -n taskflow-cfg delete pod taskflow-env-demo
kubectl apply -f pod-consumer.yaml
kubectl -n taskflow-cfg wait --for=condition=Ready pod/taskflow-env-demo --timeout=120s
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv APP_ENV
# → staging
← ahora sí, con Pod nuevo

Conclusión: configuración que cambia en caliente → montala como archivo.
Secretos y datos de arranque → env está bien (o mejor: secretKeyRef + rotación).

Errores comunes
ProblemaCausaSolución env muestra el valor viejoComportamiento esperado de envRecrear el Pod
o usar archivo montado El archivo no aparece en /etc/taskflow Falta volumes en el Pod o items
apunta a otra keyRevisá volumes[].configMap.name y items.path envFrom inyecta de más envFrom
trae todas las keys del CMUsá env.valueFrom.configMapKeyRef para filtrar El archivo tarda en
actualizarseSincronización del kubelet y cachéHacé polling con timeout; para forzarlo: borrá el Pod
y reaplicá el manifiesto Secret en el YAML del repoMala práctica kubectl create secret ... --fromliteral / External Secrets / Sealed Secrets Conflict al recrear el podEl Pod es de tipo bare Pod
(sin controller) kubectl delete pod y apply de nuevo

devops-taskflow · módulo 03 · 03_lab_configmaps_secrets_y_volumenes

