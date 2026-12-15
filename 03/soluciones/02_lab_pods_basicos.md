# Solución — `10_lab_pods_basicos.sh`

**Script generador:** `03/scripts/10_lab_pods_basicos.sh`  
**Escenario creado en:** `/tmp/lab-k8s-pods`  
**Tema:** namespace declarativo, Pod suelto, inspección con `describe` y mortalidad
del Pod (nadie lo reemplaza).

**Requisitos:** `kubectl` y un clúster accesible.

```bash
kubectl version --client
kubectl cluster-info
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/10_lab_pods_basicos.sh
cd /tmp/lab-k8s-pods
ls
# ns-pod.yaml  pod-secundario.yaml
```

El generador **sólo escribe esos YAML en `/tmp` y muestra la consigna**: no crea
namespace ni objetos en el clúster.

- `ns-pod.yaml`: namespace `taskflow-pods` + Pod `primer-pod` (nginx:1.27-alpine,
  con `requests` y `limits`).
- `pod-secundario.yaml`: Pod `pod-diagnostico` (busybox en un `while true` que
  imprime un heartbeat cada 10 s).

---

## 2. Namespace y Pod con un solo apply

```bash
kubectl apply -f ns-pod.yaml
kubectl -n taskflow-pods wait --for=condition=Ready pod/primer-pod --timeout=90s
kubectl -n taskflow-pods get pod primer-pod -o wide
```

Un solo archivo contiene dos objetos separados por `---`: el namespace se crea
antes que el Pod porque el apiserver los procesa en orden.

```
NAME         READY   STATUS    RESTARTS   AGE   IP           NODE
primer-pod   1/1     Running   0          ...   10.42.x.x   k3d-tf-lab-agent-0
```

---

## 3. Aislamiento: sin `-n` no se ve nada

```bash
# Terminal A (namespace por defecto):
kubectl get pod
# Terminal B:
kubectl get pod -A | grep taskflow-pods
```

Sin `-n` la consulta va al namespace `default`: el Pod **no aparece**. Con `-A`
aparece en la fila de `taskflow-pods`. Ese es el aislamiento por namespace: los
objetos viven en un espacio de nombres y sólo se ven desde el mismo (o con `-A`).

---

## 4. Inspección: `get -o wide` y `describe`

```bash
kubectl -n taskflow-pods get pod primer-pod -o wide
kubectl -n taskflow-pods describe pod primer-pod
```

- `get -o wide` muestra el **nodo** y la **IP** del Pod: son datos de `status`.
- `describe` combina el `spec` (imagen, recursos, puertos) con el `status`
  (condiciones, eventos, contenedor corriendo). Es la primera herramienta de
  troubleshooting: abajo de todo aparecen los **Events**.

```bash
kubectl -n taskflow-pods get pod primer-pod \
  -o jsonpath='{.spec.containers[0].resources.requests.cpu}{"\n"}'
# 50m
```

---

## 5. Segundo Pod: el escenario de diagnóstico

```bash
kubectl apply -f pod-secundario.yaml
kubectl -n taskflow-pods wait --for=condition=Ready pod/pod-diagnostico --timeout=90s
kubectl -n taskflow-pods get pod
```

Ahora hay dos Pods en el namespace, cada uno con sus etiquetas
(`app=demo-pod` / `app=diagnostico`).

```bash
kubectl -n taskflow-pods logs -f pod-diagnostico
# sigo vivo 12:00:01
# sigo vivo 12:00:11
```

---

## 6. Mortalidad: el Pod suelto NO se auto-repara

Este es el punto central del ejercicio. Un Pod creado directamente (sin
controlador detrás) **no tiene nada que lo reemplace**:

```bash
kubectl -n taskflow-pods delete pod primer-pod
sleep 5
kubectl -n taskflow-pods get pod
# NAME             READY   STATUS    RESTARTS   AGE
# pod-diagnostico   1/1     Running   0          ...
#                ^ primer-pod ya no está, y nadie lo vuelve a crear
```

Lo que observás:

- `delete pod` es definitivo: borra el objeto y su contenedor.
- No hay ReplicaSet ni otro controlador vigilando: **nadie lo recrea**.
- Sólo lo crearía de nuevo alguien (o algo) que vuelva a aplicar el manifiesto.

---

## 7. Contraste: un Deployment sí tiene controlador

```bash
kubectl create deployment web --image=nginx:1.27-alpine \
  -n taskflow-pods --dry-run=client -o yaml
```

El `dry-run` imprime el YAML de un Deployment **sin aplicarlo** (por eso el
`get deployment web` posterior no encuentra nada). Un Deployment tiene un
ReplicaSet detrás que, al borrar un Pod, crea otro al instante: ésa es la
diferencia con el Pod suelto del paso anterior.

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| `kubectl get ns taskflow-pods` | existe |
| `kubectl -n taskflow-pods get pod primer-pod` | `Running` antes del delete |
| Tras `delete pod primer-pod` | no vuelve a aparecer |
| `pod-diagnostico` | sigue `Running` |
| `kubectl get pod` (sin `-n`) | no muestra nada del lab |
| `kubectl create deployment ... --dry-run` | genera el YAML, no crea nada |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 10_lab_pods_basicos
```

## Limpieza

```bash
bash 03/cleanup/10_lab_pods_basicos.cleanup.sh
```

El cleanup muestra los objetos que va a borrar, elimina el namespace
`taskflow-pods` (con sus dos Pods) y `/tmp/lab-k8s-pods`. No toca otros
namespaces ni archivos del curso. Para limpiar todo el bloque nuevo de una vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
