# Solución — `13_lab_pod_vs_deployment_selfhealing.sh`

**Script generador:** `03/scripts/13_lab_pod_vs_deployment_selfhealing.sh`  
**Escenario creado en:** `/tmp/lab-k8s-selfhealing`  
**Tema:** jerarquía `Deployment → ReplicaSet → Pod`, auto-reparación y escalado.

**Requisitos:** `kubectl` y un clúster accesible.

```bash
kubectl version --client
kubectl cluster-info
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/13_lab_pod_vs_deployment_selfhealing.sh
cd /tmp/lab-k8s-selfhealing
ls
# deployment.yaml  ns.yaml  pod-suelto.yaml
```

- `pod-suelto.yaml`: Pod `pod-suelto` sin controlador detrás.
- `deployment.yaml`: Deployment `web-selfhealing` con **3 réplicas** de
  `nginx:1.27-alpine`.

---

## 2. Namespace y despliegue simultáneo

```bash
kubectl apply -f ns.yaml
kubectl apply -f pod-suelto.yaml -f deployment.yaml
kubectl -n taskflow-selfhealing rollout status deployment/web-selfhealing --timeout=180s
kubectl -n taskflow-selfhealing get pod
```

---

## 3. La jerarquía Deploy → RS → Pod

```bash
kubectl -n taskflow-selfhealing get deploy,rs,pod -o wide
```

```
NAME                              DESIRED   CURRENT   READY
deployment.apps/web-selfhealing   3         3         3

NAME                                        DESIRED   CURRENT   READY
replicaset.apps/web-selfhealing-6c64db46    3         3         3

NAME                                         READY   STATUS    NODE
pod/pod-suelto                               1/1     Running   …
pod/web-selfhealing-6c64db46-…               1/1     Running   …
```

- El nombre del ReplicaSet lleva el **hash del pod-template** del Deployment
  (`web-selfhealing-6c64db46`): si cambia el template, nace otro ReplicaSet y
  el Deployment hace el *rolling update*.
- `DESIRED/CURRENT/READY` del Deployment = lo que pide el controlador; el
  ReplicaSet es quien realmente mantiene los Pods.
- `pod-suelto` está en el mismo namespace pero **no** pertenece a la jerarquía.

---

## 4. Matar el Pod suelto: nadie lo reemplaza

```bash
kubectl -n taskflow-selfhealing delete pod pod-suelto
sleep 5
kubectl -n taskflow-selfhealing get pod
# sigue habiendo sólo los 3 Pods del Deployment
```

Mismo resultado que en el lab 10: sin controlador, el Pod no vuelve. Es el
contraste que da sentido al ejercicio.

---

## 5. Matar un Pod del Deployment: el ReplicaSet repone al instante

```bash
kubectl -n taskflow-selfhealing get pod -l app=web-selfhealing
kubectl -n taskflow-selfhealing delete pod <uno-de-ellos>
kubectl -n taskflow-selfhealing get pod -w
```

Al borrarlo, el ReplicaSet detecta `current < desired` y crea un Pod nuevo con
otro nombre aleatorio. En segundos volvés a tener 3 Pods `Running`:

- el nombre cambia (los Pods son desechables),
- el ReplicaSet es el que vigila (`selector` con `app: web-selfhealing`),
- nadie toca el Deployment ni crea un segundo ReplicaSet.

---

## 6. Escalar a 5 réplicas

```bash
kubectl -n taskflow-selfhealing scale deployment/web-selfhealing --replicas=5
kubectl -n taskflow-selfhealing get deploy,rs,pod
```

- `DESIRED` pasa a 5 y el **mismo** ReplicaSet crea dos Pods más: no aparece
  un RS nuevo (el escalado no cambia el template).
- Para ver el cambio de template (y por ende un RS nuevo) habría que editar,
  por ejemplo, la imagen del Deployment: ahí sí hay *rolling update*.

```bash
kubectl -n taskflow-selfhealing get rs --sort-by=.metadata.creationTimestamp
```

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| jerarquía | 1 Deployment → 1 ReplicaSet (con hash) → Pods |
| borrar `pod-suelto` | **no** se recrea |
| borrar un Pod del Deployment | vuelve a haber 3 `Running` con nombres nuevos |
| `scale --replicas=5` | 5 réplicas Ready, sigue **un** solo RS |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 13_lab_pod_vs_deployment_selfhealing
```

## Limpieza

```bash
bash 03/cleanup/13_lab_pod_vs_deployment_selfhealing.cleanup.sh
```

El cleanup muestra los objetos que va a borrar, elimina el namespace
`taskflow-selfhealing` (Deployment, ReplicaSet y Pods incluidos) y
`/tmp/lab-k8s-selfhealing`. No toca otros namespaces ni archivos del curso.
Para limpiar todo el bloque nuevo de una vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
