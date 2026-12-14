# Solución — `11_lab_ciclo_de_vida_pod.sh`

**Script generador:** `03/scripts/11_lab_ciclo_de_vida_pod.sh`  
**Escenario creado en:** `/tmp/lab-k8s-lifecycle`  
**Tema:** fases del Pod, `restartPolicy`, `CrashLoopBackOff`, `Last State` y
`kubectl logs --previous`.

**Requisitos:** `kubectl` y un clúster accesible.

```bash
kubectl version --client
kubectl cluster-info
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/11_lab_ciclo_de_vida_pod.sh
cd /tmp/lab-k8s-lifecycle
ls
# ns-pods.yaml  pod-crasheo.yaml  pod-exito.yaml  pod-fallo.yaml
```

Tres Pods, un caso por archivo:

| Pod | Comando | `restartPolicy` | Resultado esperado |
|---|---|---|---|
| `pod-exito` | imprime y termina | `Never` | `Succeeded` |
| `pod-fallo` | `exit 1` | `Never` | `Failed` |
| `pod-crasheo` | `exit 1` | `Always` | `CrashLoopBackOff` |

---

## 2. Namespace y lanzamiento

```bash
kubectl apply -f ns-pods.yaml
kubectl apply -f pod-exito.yaml -f pod-fallo.yaml -f pod-crasheo.yaml
kubectl -n taskflow-lifecycle get pod -w
```

Con `-w` ves las fases cambiar en vivo: `Pending → Running → Succeeded/Failed`,
y en `pod-crasheo` la típica danza `Running → Error → CrashLoopBackOff → Running…`.

---

## 3. Fase final de cada caso

```bash
kubectl -n taskflow-lifecycle get pod
```

```
NAME          READY   STATUS      RESTARTS   AGE
pod-crasheo   0/1     CrashLoopBackOff   3     ...
pod-exito     0/1     Succeeded          0     ...
pod-fallo     0/1     Failed             0     ...
```

- **`Succeeded`**: el proceso terminó con código 0 y, con `Never`, no se
  reintenta. Es el estado final de una tarea bien hecha.
- **`Failed`**: terminó con código distinto de 0 y con `Never`: también es
  final, sin reinicios.
- **`CrashLoopBackOff`**: con `Always`, el kubelet reintenta con un *back-off*
  creciente (10 s, 20 s, 40 s… hasta 5 min). La fase `Running` que llega a
  verse es sólo el instante entre intento e intento.

```bash
kubectl -n taskflow-lifecycle get pod pod-crasheo
# RESTARTS va subiendo: 1, 2, 3…
kubectl -n taskflow-lifecycle describe pod pod-crasheo | grep -A4 'Last State'
# Last State: Terminated
#   Reason: Error
#   Exit Code: 1
```

`Last State` cuenta por qué terminó el intento **anterior**; `Restart Count`
cuántos intentos se llevaron.

---

## 4. Logs de cada caso

```bash
kubectl -n taskflow-lifecycle logs pod-exito
# arranque OK
# termine sin errores

kubectl -n taskflow-lifecycle logs pod-fallo
# error simulado          (va por stderr, pero igual queda en los logs)

kubectl -n taskflow-lifecycle logs pod-crasheo
# arranque fragil
```

Los logs son **del contenedor actual**: mientras el back-off espera, el
contenedor está caído y `logs` devuelve lo último que alcanzó a imprimir.

---

## 5. El intento anterior: `logs --previous`

```bash
kubectl -n taskflow-lifecycle logs pod-crasheo --previous
```

Devuelve la salida del contenedor **previo al último reinicio**: es la forma de
ver qué imprimió el intento que falló, sin esperar a que el siguiente también
falle. Requiere que haya existido un intento anterior (por eso sirve con
`Always`, no con un Pod recién creado).

---

## 6. `restartPolicy` es inmutable en un Pod existente

```bash
sed 's/name: pod-fallo$/name: pod-fallo-always/; s/restartPolicy: Never/restartPolicy: Always/' \
  pod-fallo.yaml > pod-fallo-always.yaml
kubectl -n taskflow-lifecycle delete pod pod-fallo
kubectl apply -f pod-fallo-always.yaml
kubectl -n taskflow-lifecycle get pod -w
```

Mismo comando, misma falla: ahora con `Always` el Pod **no** termina en
`Failed` — reintenta indefinidamente (`CrashLoopBackOff` con reinicios
crecientes). El error es idéntico; lo que cambia es la política del kubelet.

Para cambiar la política de un Pod existente hay que **borrarlo y recrearlo**
(el campo es inmutable en el `spec` de un Pod; en un Deployment sí se actualiza
el template y los Pods nuevos nacen con la política nueva).

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| `pod-exito` | `Succeeded`, logs con la salida final |
| `pod-fallo` | `Failed`, logs con el error |
| `pod-crasheo` | `CrashLoopBackOff`, `RESTARTS >= 2` |
| `describe` de `pod-crasheo` | `Last State: Reason: Error` |
| `logs pod-crasheo --previous` | devuelve salida del intento previo |
| `pod-fallo-always` | reinicios >= 1 y **no** queda en `Failed` |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 11_lab_ciclo_de_vida_pod
```

## Limpieza

```bash
bash 03/cleanup/11_lab_ciclo_de_vida_pod.cleanup.sh
```

El cleanup muestra los objetos que va a borrar, elimina el namespace
`taskflow-lifecycle` (con los cuatro Pods del ejercicio) y
`/tmp/lab-k8s-lifecycle`. No toca otros namespaces ni archivos del curso. Para
limpiar todo el bloque nuevo de una vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
