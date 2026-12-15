# Solución — `04_lab_dryrun_y_manifiestos.sh`

**Script generador:** `03/scripts/04_lab_dryrun_y_manifiestos.sh`  
**Escenario creado en:** `/tmp/lab-k8s-dryrun`  
**Tema:** `kubectl create/apply --dry-run=client|server`, validación y defaulting del apiserver, `kubectl diff` y aplicación real de manifiestos.

**Requisitos:** clúster (`minikube`, `kind`, `k3s`...) y `kubectl` conectado. El server dry-run necesita acceso al apiserver y permisos equivalentes a una creación/actualización real.

```bash
kubectl version --client
kubectl cluster-info
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/04_lab_dryrun_y_manifiestos.sh
cd /tmp/lab-k8s-dryrun
ls    # deployment.yaml  service.yaml
```

El generador **sólo escribe esos YAML en `/tmp` y muestra la consigna**: no crea namespace ni objetos en el clúster.

Creá el namespace para poder probar también las operaciones del lado del servidor:

```bash
kubectl create ns taskflow-dryrun
```

Si estás repitiendo el ejercicio y ya existen los objetos del lab, primero ejecutá su cleanup o borrá únicamente `deployment/taskflow-web` y `service/taskflow-web-svc` dentro de `taskflow-dryrun`. Para comprobar que un dry-run no persistió un objeto, ese objeto tiene que estar ausente antes de la prueba.

---

## 2. `kubectl create`: client dry-run versus server dry-run

### 2.1 Deployment sin persistir

```bash
kubectl -n taskflow-dryrun create deployment taskflow-web \
  --image=nginx:1.27-alpine --replicas=2 \
  --dry-run=client -o yaml > create-client-deployment.yaml

kubectl -n taskflow-dryrun create deployment taskflow-web \
  --image=nginx:1.27-alpine --replicas=2 \
  --dry-run=server -o yaml > create-server-deployment.yaml
```

### 2.2 Service sin persistir

```bash
kubectl -n taskflow-dryrun create service clusterip taskflow-web-svc \
  --tcp=80:80 --dry-run=client -o yaml > create-client-service.yaml

kubectl -n taskflow-dryrun create service clusterip taskflow-web-svc \
  --tcp=80:80 --dry-run=server -o yaml > create-server-service.yaml
```

Los cuatro archivos anteriores son **salidas de demostración**, no los manifiestos que se aplicarán al final. En particular, el Service imperativo no reemplaza al `service.yaml` fuente, que ya contiene el selector correcto.

Comprobación después de **cada** modo (o, como mínimo, al terminar ambos):

```bash
kubectl -n taskflow-dryrun get deployment taskflow-web --ignore-not-found
kubectl -n taskflow-dryrun get service taskflow-web-svc --ignore-not-found
# Ambas salidas deben quedar vacías.
```

| Modo | ¿Necesita apiserver? | ¿Qué demuestra? |
|---|---|---|
| `--dry-run=client` | Sólo puede necesitar descubrimiento/esquema según el comando | Construye y valida localmente la solicitud; no envía la mutación para persistirla |
| `--dry-run=server` | Sí | El apiserver ejecuta validación, defaulting y la cadena de admission aplicable, pero no persiste el objeto |

Server dry-run **no** prueba que haya imágenes descargables, CPU suficiente, nodos admisibles o que un Pod vaya a arrancar. Tampoco crea el objeto en etcd. Los webhooks de admission que participan deben respetar la semántica de dry-run.

---

## 3. Validar los manifiestos fuente con `apply`

Repetí la prueba ahora con los archivos entregados:

```bash
kubectl apply -f deployment.yaml --dry-run=client -o yaml > apply-client-deployment.yaml
kubectl apply -f service.yaml --dry-run=client -o yaml > apply-client-service.yaml

kubectl apply -f deployment.yaml --dry-run=server -o yaml > apply-server-deployment.yaml
kubectl apply -f service.yaml --dry-run=server -o yaml > apply-server-service.yaml

kubectl -n taskflow-dryrun get deployment taskflow-web --ignore-not-found
kubectl -n taskflow-dryrun get service taskflow-web-svc --ignore-not-found
# Siguen sin existir.
```

Compará el resultado del Deployment. El servidor completa campos que el archivo fuente omitió, por ejemplo:

```bash
grep -E 'progressDeadlineSeconds:|revisionHistoryLimit:|restartPolicy:|dnsPolicy:' \
  apply-server-deployment.yaml
```

Valores habituales: `progressDeadlineSeconds: 600`, `revisionHistoryLimit: 10`, `restartPolicy: Always` y `dnsPolicy: ClusterFirst`. La salida exacta depende de la versión y de la configuración del clúster; esos campos visibles son evidencia de **defaulting**, mientras que una respuesta exitosa del server dry-run evidencia que la solicitud pasó las validaciones y admission configuradas.

Usar `=client` y `=server` explícitamente evita la ambigüedad del antiguo `--dry-run` booleano.

---

## 4. Aplicación real y verificación

```bash
kubectl apply -f deployment.yaml -f service.yaml
kubectl -n taskflow-dryrun rollout status deployment/taskflow-web --timeout=240s
kubectl -n taskflow-dryrun get deploy,pods -o wide
kubectl -n taskflow-dryrun get service,endpoints taskflow-web-svc
```

El Service debe reunir dos IPs ready. La propagación a Endpoints/EndpointSlice es asíncrona; si acaba de terminar el rollout, reintentá con un timeout en lugar de asumir que aparecen en el mismo instante.

```bash
kubectl -n taskflow-dryrun get endpointslice \
  -l kubernetes.io/service-name=taskflow-web-svc
```

---

## 5. `kubectl diff`: diferencias y códigos de salida

`kubectl diff` compara el estado deseado del archivo con el objeto del clúster. **No aplica el cambio.**

### 5.1 Sin cambios: exit `0`

```bash
DIFF_RC=0
KUBECTL_EXTERNAL_DIFF= kubectl diff -f deployment.yaml -f service.yaml || DIFF_RC=$?
echo "exit=$DIFF_RC"     # 0
```

No debería mostrar diferencias. Vaciar `KUBECTL_EXTERNAL_DIFF` para esta comprobación evita que un diff externo configurado en el entorno cambie el formato o el código esperado.

### 5.2 Cambio temporal a 3 réplicas: exit `1`

Trabajá sobre una copia para no perder la referencia fuente:

```bash
sed 's/^  replicas: 2$/  replicas: 3/' deployment.yaml > deployment-3-replicas.yaml
grep '^  replicas:' deployment.yaml deployment-3-replicas.yaml
# deployment.yaml: 2; copia temporal: 3

DIFF_RC=0
KUBECTL_EXTERNAL_DIFF= kubectl diff -f deployment-3-replicas.yaml || DIFF_RC=$?
echo "exit=$DIFF_RC"     # 1: hay diferencias
```

El diff debe mostrar el cambio de `replicas: 2` a `replicas: 3`; el clúster continúa con 2. Para dejar explícita la reconciliación final:

```bash
kubectl apply -f deployment.yaml -f service.yaml
kubectl -n taskflow-dryrun rollout status deployment/taskflow-web --timeout=240s
kubectl -n taskflow-dryrun get deploy taskflow-web \
  -o jsonpath='desired={.spec.replicas} ready={.status.readyReplicas}{"\n"}'
# desired=2 ready=2
```

| Código | Significado | Acción correcta |
|---:|---|---|
| `0` | No hay diferencias | No hace falta aplicar |
| `1` | Hay diferencias | Revisar el diff; no es un error de ejecución |
| `>1` | Falló `kubectl` o el programa de diff | Leer stderr y corregir; **no** interpretarlo como “hay cambios” |

Capturá `$?` inmediatamente o usá el patrón `RC=0; comando || RC=$?`. Con `set -e`, un exit `1` sin protección terminaría el script aunque represente el resultado esperado “hay diferencias”.

---

## 6. Los manifiestos fuente son la referencia

Una exportación como:

```bash
kubectl -n taskflow-dryrun get deployment taskflow-web -o yaml > deployment-exportado.yaml
```

produce una **fotografía del objeto vivo**, no un manifiesto fuente limpio. Puede incluir:

- `.status` y condiciones del controlador;
- `metadata.uid`, `resourceVersion`, `generation`, `creationTimestamp` y `managedFields`;
- annotations de operaciones anteriores;
- campos completados por defaulting y, en un Service, datos asignados por el clúster como `clusterIP`.

No uses ese export como reemplazo automático de `deployment.yaml` ni de `service.yaml`. Aplicarlo puede introducir ruido, campos innecesarios o conflictos. La referencia declarativa son los manifiestos fuente revisados y versionados; el objeto exportado sirve para inspección o diagnóstico. Si realmente necesitás reconstruir un manifiesto desde un recurso vivo, limpiá y revisá conscientemente esos campos para tu versión de Kubernetes.

---

## 7. Respuesta ejecutable

Desde la raíz del repositorio:

```bash
bash 03/soluciones/04_lab_dryrun_y_manifiestos.answers.sh
```

La respuesta deja una baseline vacía de los dos objetos del lab, prueba ambos dry-run con `create` y `apply`, comprueba que no persistan, aplica los YAML, espera rollout/endpoints, valida los códigos `0` y `1` de `diff` y termina con 2 réplicas listas.

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| Server dry-run dice que el namespace no existe | El servidor valida el contexto real | Crear `taskflow-dryrun` antes de la prueba |
| “AlreadyExists” al usar `create` sin dry-run | `create` no es una actualización idempotente | Usar `apply` para reconciliar o revisar el objeto existente |
| El Deployment aparece después del dry-run | Ya existía antes o se omitió `--dry-run` | Vaciar la baseline del lab y verificar con `--ignore-not-found` |
| Se espera que server dry-run descargue la imagen | El kubelet no participa | Hacer la aplicación real y observar rollout/Pods |
| El script termina cuando `diff` devuelve 1 | `set -e` y el significado especial del código | Capturar el código con `... || RC=$?` |
| Se trata un código `>1` como diferencias | Confusión de contrato de `diff` | Corregir el error mostrado en stderr |
| Resultado de diff inesperado | `KUBECTL_EXTERNAL_DIFF` o versión desalineada de cliente/servidor | Vaciar esa variable para el lab y revisar `kubectl version` |
| Endpoints vacíos recién aplicado | Propagación asíncrona o selector incorrecto | Esperar con timeout y comprobar `app: taskflow-web` |
| Se reaplica un `get -o yaml` completo | Se confunde estado exportado con fuente | Mantener los YAML fuente como referencia |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/04_lab_dryrun_y_manifiestos.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 04_lab_dryrun_y_manifiestos
```

## 9. Limpieza

Desde la raíz del repositorio:

```bash
bash 03/cleanup/04_lab_dryrun_y_manifiestos.cleanup.sh
```

El cleanup es idempotente, espera la eliminación del namespace y borra únicamente `taskflow-dryrun` y `/tmp/lab-k8s-dryrun`.
