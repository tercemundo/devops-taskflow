# Solución — `15_lab_statefulset_identidad_y_dns.sh`

**Script generador:** `03/scripts/15_lab_statefulset_identidad_y_dns.sh`  
**Escenario creado en:** `/tmp/lab-k8s-sts`  
**Tema:** StatefulSet con Service headless, identidad estable por réplica,
DNS nombrado por ordinal y `volumeClaimTemplates` (desafío 04 del capítulo).

**Requisitos:** `kubectl`, un clúster accesible y una StorageClass `default`
con aprovisionador dinámico. Distinto del lab 09 (que desplegaba MariaDB):
acá el foco es la **identidad y el DNS**, con nginx como carga.

```bash
kubectl version --client
kubectl cluster-info
kubectl get storageclass
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/15_lab_statefulset_identidad_y_dns.sh
cd /tmp/lab-k8s-sts
ls
# ns.yaml  service-headless.yaml  statefulset.yaml
```

- `service-headless.yaml`: Service `web-headless` con `clusterIP: None`.
- `statefulset.yaml`: StatefulSet `web-sts` (3 réplicas de `nginx:1.27-alpine`),
  `serviceName: web-headless`, monta `/usr/share/nginx/html` desde un
  `volumeClaimTemplates` de **20 Mi** (sin fijar `storageClassName`: usa la
  clase por defecto).

---

## 2. Namespace, Service headless y StatefulSet

```bash
kubectl apply -f ns.yaml -f service-headless.yaml
kubectl apply -f statefulset.yaml
kubectl -n taskflow-sts get pod -w
```

La creación es **ordenada**: `web-sts-0`, después `web-sts-1`, después
`web-sts-2` — cada uno sólo arranca cuando el anterior está `Ready`
(`podManagementPolicy: OrderedReady`, el default).

---

## 3. Identidad: nombres ordinales y un PVC por réplica

```bash
kubectl -n taskflow-sts get sts,svc,pvc,pod
```

```
NAME              READY   AGE
statefulset/web-sts   3     …

NAME           TYPE        CLUSTER-IP   …
service/web-headless   None      …

NAME                    STATUS   VOLUME
persistentvolumeclaim/www-web-sts-0   Bound    pvc-…
persistentvolumeclaim/www-web-sts-1   Bound    pvc-…
persistentvolumeclaim/www-web-sts-2   Bound    pvc-…

NAME          READY   STATUS
pod/web-sts-0   1/1     Running
pod/web-sts-1   1/1     Running
pod/web-sts-2   1/1     Running
```

- El nombre del Pod incluye el **ordinal** (`-0`, `-1`, `-2`): es su identidad.
- `volumeClaimTemplates` crea **un PVC por Pod** (`www-web-sts-N`), no uno
  compartido: cada réplica tiene su propio disco.

---

## 4. DNS por réplica (gracias al Service headless)

Con `clusterIP: None` el DNS devuelve las **IPs de los Pods**, y el StatefulSet
publica un registro por ordinal:

```bash
kubectl -n taskflow-sts run dns --rm -it --restart=Never --image=busybox:1.36 -- \
  sh -c 'nslookup web-sts-0.web-headless; nslookup web-sts-1.web-headless'
```

```
Name:      web-sts-0.web-headless
Address:   10.42.x.x
```

Formato: `<pod>.<servicio>.<namespace>.svc.cluster.local`. Como cada Pod tiene
IP propia y nombre propio, algo puede apuntar **directamente a una réplica**
(bases de réplica, nodos de una cola, etc.). Con un Service normal no se puede:
sólo hay un `clusterIP` que balancea.

---

## 5. Borrar la réplica 1: mismo nombre, mismo PVC, otro UID

```bash
kubectl -n taskflow-sts get pod web-sts-1 -o jsonpath='{.metadata.uid}{"\n"}'
kubectl -n taskflow-sts delete pod web-sts-1
kubectl -n taskflow-sts get pod web-sts-1 -o jsonpath='{.metadata.uid}{"\n"}'
kubectl -n taskflow-sts get pvc www-web-sts-1 -o jsonpath='{.metadata.uid}{"\n"}'
```

Al borrarlo, el StatefulSet **recrea `web-sts-1`** (mismo nombre, otro UID) y
le reasigna **el mismo PVC** (mismo UID): el disco y el nombre sobreviven al
Pod. Esa es la identidad estable. En un Deployment el Pod nuevo tendría un
nombre aleatorio y, sin `volumeClaimTemplate`, ni siquiera un disco propio.

---

## 6. Escalar 3 → 5 → 3

```bash
kubectl -n taskflow-sts scale sts/web-sts --replicas=5
kubectl -n taskflow-sts get pod
# web-sts-0 … web-sts-4

kubectl -n taskflow-sts scale sts/web-sts --replicas=3
kubectl -n taskflow-sts get pod
# web-sts-0 web-sts-1 web-sts-2
```

- Escalar hacia arriba agrega ordinales en orden (`-3`, luego `-4`).
- Escalar hacia abajo **borra en orden inverso** (`-4`, luego `-3`): las
  réplicas con índice menor nunca se tocan.
- **Los PVC no se borran al bajar de réplica**: `www-web-sts-3/4` quedan
  (y se reusan si volvés a escalar). Sólo el borrado del namespace los elimina.

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| `svc/web-headless` | `clusterIP: None` |
| Pods | `web-sts-0/1/2`, creados en orden |
| PVCs | `www-web-sts-0/1/2`, todos `Bound` |
| `nslookup web-sts-N.web-headless` | resuelve la IP de cada réplica |
| delete `web-sts-1` | vuelve con el mismo nombre y el mismo PVC |
| escalar 5 → 3 | se borran `-4` y `-3` (orden inverso) |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 15_lab_statefulset_identidad_y_dns
```

## Limpieza

```bash
bash 03/cleanup/15_lab_statefulset_identidad_y_dns.cleanup.sh
```

El cleanup muestra el namespace y el PVC `www-web-sts-0` (con el PV asociado
sólo si su `claimRef` coincide exactamente), borra `taskflow-sts` —StatefulSet,
Service, Pods y PVC incluidos— y `/tmp/lab-k8s-sts`, y espera a que el
aprovisionador reclame el PV si su política es `Delete`. Nunca ejecuta
`kubectl delete pv`. Para limpiar todo el bloque nuevo de una vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
