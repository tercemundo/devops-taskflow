# Solución — `12_lab_viaje_del_pod_events_y_logs.sh`

**Script generador:** `03/scripts/12_lab_viaje_del_pod_events_y_logs.sh`  
**Escenario creado en:** `/tmp/lab-k8s-viaje`  
**Tema:** el viaje de un Pod (`Scheduled → Pulling → Pulled → Created → Started`),
`describe`, `get events` y troubleshooting de imágenes con `ErrImagePull`.

**Requisitos:** `kubectl`, un clúster accesible y acceso a un registry para
`nginx:1.27-alpine` (si está cacheada en el nodo, el pull igual se registra
porque el Pod usa `imagePullPolicy: Always`).

```bash
kubectl version --client
kubectl cluster-info
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/12_lab_viaje_del_pod_events_y_logs.sh
cd /tmp/lab-k8s-viaje
ls
# ns-pod.yaml  pod-imagen-rota.yaml
```

- `ns-pod.yaml`: namespace `taskflow-viaje` + Pod `viaje-web`
  (`nginx:1.27-alpine` con `imagePullPolicy: Always`).
- `pod-imagen-rota.yaml`: Pod `pod-imagen-rota` con una imagen inexistente
  (`nginx:9.9.9-no-existe`) para practicar troubleshooting.

---

## 2. El viaje en vivo

```bash
kubectl apply -f ns-pod.yaml
kubectl -n taskflow-viaje get pod viaje-web -w
```

`-w` muestra la transición `Pending → Running` apenas el kubelet termina de
arrancar el contenedor.

---

## 3. Los eventos cuentan la historia

```bash
kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp
```

```
Scheduled   default-scheduler   Successfully assigned taskflow-viaje/viaje-web to k3d-…
Pulling     kubelet             spec.containers{nginx}: Pulling image "nginx:1.27-alpine"
Pulled      kubelet             spec.containers{nginx}: Successfully pulled image …
Created     kubelet             spec.containers{nginx}: Container created
Started     kubelet             spec.containers{nginx}: Container started
```

Cada evento es una etapa del viaje:

1. **Scheduled**: el scheduler eligió el nodo (o dijo por qué no podía).
2. **Pulling**: el kubelet pidió la imagen al registry.
3. **Pulled**: la imagen llegó al nodo (o ya estaba y la verificó).
4. **Created / Started**: runtime creó y arrancó el contenedor.

```bash
kubectl -n taskflow-viaje describe pod viaje-web
```

`describe` junta el viaje completo: `Name/Namespace/Node` del lado del spec,
`Status`, `Conditions` (`Ready: True`), `Events` al final. Es el primer
comando de troubleshooting ante un Pod que no arranca.

---

## 4. Troubleshooting: imagen inexistente

```bash
kubectl apply -f pod-imagen-rota.yaml
kubectl -n taskflow-viaje describe pod pod-imagen-rota | tail -12
```

```
Warning  ErrImagePull  …  Failed to pull image "nginx:9.9.9-no-existe": …
Warning  ImagePullBackOff  …  Back-off pulling image "nginx:9.9.9-no-existe"
```

- **`ErrImagePull`**: el intento de pull falló (imagen inexistente, sin
  permisos, red caída).
- **`ImagePullBackOff`**: el kubelet reintenta con back-off creciente; el Pod
  queda en fase `Pending` con el contenedor en `waiting`.

```bash
kubectl -n taskflow-viaje get pod pod-imagen-rota
# NAME            READY   STATUS             RESTARTS   AGE
# pod-imagen-rota 0/1     ImagePullBackOff   0          …
```

Los eventos distinguen de un vistazo un problema de **pull** de un problema
de **ejecución** (`CrashLoopBackOff`, que aparece después de que la imagen
llegó y el proceso falló).

---

## 5. Corregir con `kubectl set image`

```bash
kubectl -n taskflow-viaje set image pod/pod-imagen-rota web=nginx:1.27-alpine
kubectl -n taskflow-viaje get pod pod-imagen-rota -w
```

El campo `image` **sí es actualizable** en un Pod existente (a diferencia de
`restartPolicy` o los volúmenes). El kubelet vuelve a intentar el pull con el
nombre corregido y el Pod pasa a `Running`; los eventos muestran el nuevo
`Pulling → Pulled → Created → Started`.

```bash
kubectl -n taskflow-viaje get events --sort-by=.lastTimestamp | tail -5
```

---

## 6. Estado final

```bash
kubectl -n taskflow-viaje get pod
# NAME             READY   STATUS    RESTARTS   AGE
# pod-imagen-rota  1/1     Running   0          …
# viaje-web        1/1     Running   0          …
```

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| `viaje-web` | `Running` con eventos Scheduled/Pulling/Pulled/Started |
| `describe viaje-web` | nodo asignado, `Ready: True`, `containerID` real |
| `pod-imagen-rota` | entra en `ErrImagePull` / `ImagePullBackOff` |
| eventos del Pod roto | `Failed to pull image` / `Back-off pulling image` |
| tras `set image` | pasa a `Running` con un pull posterior exitoso |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 12_lab_viaje_del_pod_events_y_logs
```

## Limpieza

```bash
bash 03/cleanup/12_lab_viaje_del_pod_events_y_logs.cleanup.sh
```

El cleanup muestra los objetos que va a borrar, elimina el namespace
`taskflow-viaje` (con los dos Pods) y `/tmp/lab-k8s-viaje`. No toca otros
namespaces ni archivos del curso. Para limpiar todo el bloque nuevo de una vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
