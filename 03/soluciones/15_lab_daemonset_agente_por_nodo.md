# Solución — `16_lab_daemonset_agente_por_nodo.sh`

**Script generador:** `03/scripts/16_lab_daemonset_agente_por_nodo.sh`  
**Escenario creado en:** `/tmp/lab-k8s-daemonset`  
**Tema:** DaemonSet (un Pod por nodo), `hostPath`, downward API y `tolerations`
(desafío 05 del capítulo).

**Requisitos:** `kubectl`, un clúster accesible; `docker` en el host sólo para
verificar el archivo del lado del nodo (k3d).

```bash
kubectl version --client
kubectl cluster-info
kubectl get nodes
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/16_lab_daemonset_agente_por_nodo.sh
cd /tmp/lab-k8s-daemonset
ls
# daemonset.yaml  ns.yaml
```

`daemonset.yaml` define el DaemonSet `log-agent`:

- **busybox** en un `while true` que escribe un heartbeat cada 30 s en
  `/var/log/taskflow-agent/heartbeat.log`.
- **downward API**: env `NODE_NAME` (`spec.nodeName`) y `POD_IP`
  (`status.hostIP`), para que cada agente se identifique.
- **hostPath** `DirectoryOrCreate`: monta ese directorio del nodo.
- **tolerations**: acepta el taint `node-role.kubernetes.io/control-plane`
  (para que también corra en el nodo server).
- Sin `nodeSelector`: debe cubrir **todos** los nodos.

---

## 2. Aplicar y esperar un Pod por nodo

```bash
kubectl apply -f ns.yaml -f daemonset.yaml
kubectl -n taskflow-daemonset get ds
```

```
NAME        DESIRED   CURRENT   READY   NODE-SELECTOR   AGE
log-agent   3         3         3       <none>          …
```

`DESIRED` = cantidad de nodos: el DaemonSet controller garantiza un Pod en
cada nodo (y sólo en uno). Si agregás un nodo al clúster, `DESIRED` sube y el
controller crea el Pod nuevo automáticamente.

```bash
kubectl -n taskflow-daemonset get pod -o wide
```

---

## 3. Un Pod exactamente por nodo

```bash
kubectl -n taskflow-daemonset get pod \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.nodeName}{"\n"}{end}'
```

Un Pod por nodo, con nombre generado aleatoriamente (el DaemonSet no da
identidad fija: eso es cosa de los StatefulSets).

---

## 4. downward API en acción

```bash
kubectl -n taskflow-daemonset exec <pod> -- printenv NODE_NAME POD_IP
# k3d-tf-lab-agent-0
# 172.22.0.4
```

El valor **no está en el manifiesto**: lo inyecta el kubelet desde
`valueFrom.fieldRef` (`spec.nodeName` y `status.hostIP`) al crear el Pod. Es
la forma de que un contenedor sepa dónde está corriendo sin hardcodear nada.

---

## 5. hostPath: el mismo archivo en el Pod y en el nodo

```bash
kubectl -n taskflow-daemonset exec <pod> -- \
  tail -3 /var/log/taskflow-agent/heartbeat.log
# 2026-…+00:00 agente=k3d-tf-lab-agent-0 hostIP=172.22.0.6 heartbeat
```

Y desde el host (nodo k3d):

```bash
docker exec k3d-tf-lab-agent-0 tail -3 /var/log/taskflow-agent/heartbeat.log
# idéntica salida
```

El directorio vive **en el nodo**: el Pod lo monta desde ahí. Si el Pod muere,
el archivo sigue ahí (evidencia forense). Si querés persistencia entre Pods,
ese es el camino; la contra es que el archivo queda atado al nodo.

---

## 6. Etiquetar un nodo no cambia la cobertura

```bash
kubectl label node <nodo> area=lab --overwrite
kubectl -n taskflow-daemonset get ds
# DESIRED sigue siendo = cantidad de nodos
```

Sin `nodeSelector` ni `affinity`, el DaemonSet cubre todos los nodos
independientemente de sus etiquetas. Para filtrar nodos habría que agregar
`nodeSelector`/`affinity` al template.

---

## 7. Borrar el DaemonSet

```bash
kubectl -n taskflow-daemonset delete ds log-agent
kubectl -n taskflow-daemonset get pod
# (vacío)
docker exec <nodo> ls /var/log/taskflow-agent/
# heartbeat.log   <- el archivo queda como evidencia
```

Los Pods se eliminan con el DaemonSet; el directorio `hostPath` **permanece
en el nodo** (el cleanup lo borra explícitamente).

### Verificaciones finales esperadas

| Qué mirar | Resultado |
|---|---|
| `get ds` | `DESIRED` = cantidad de nodos |
| `get pod -o wide` | un Pod en cada nodo, nodos distintos |
| `printenv NODE_NAME` | coincide con `spec.nodeName` (downward API) |
| `tail` del heartbeat en el Pod y en el host | mismo archivo, mismo contenido |
| `label node` | la cobertura no cambia |
| `delete ds` | Pods desaparecen, archivo en el nodo queda |

---

## Ascii-cinema

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 16_lab_daemonset_agente_por_nodo
```

## Limpieza

```bash
bash 03/cleanup/16_lab_daemonset_agente_por_nodo.cleanup.sh
```

El cleanup muestra el namespace, el directorio `/tmp/lab-k8s-daemonset` y el
directorio `hostPath` en cada nodo; elimina `taskflow-daemonset` (DaemonSet y
Pods incluidos), el directorio del lab y **también
`/var/log/taskflow-agent` dentro de cada nodo k3d** (vía `docker exec`). No
toca otros namespaces ni nodos ajenos. Para limpiar todo el bloque nuevo de una
vez:

```bash
bash 03/cleanup_total_10_16.sh --si
```
