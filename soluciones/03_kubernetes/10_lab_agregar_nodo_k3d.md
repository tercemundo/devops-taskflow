# Solución — `10_lab_agregar_nodo_k3d.sh`

**Script generador:** `scripts/03_kubernetes/10_lab_agregar_nodo_k3d.sh`
**Escenario creado en:** `/tmp/lab-k8s-add-node`
**Respuesta ejecutable:** `soluciones/03_kubernetes/10_lab_agregar_nodo_k3d.answers.sh`
**Tema:** escalar un cluster **k3d** agregando un nodo worker, etiquetarlo, y las operaciones de mantenimiento `cordon` / `drain` / `uncordon`.

> Nota: este ejercicio es el que deja al cluster con **dos agents**
> (`k3d-tf-lab-agent-0` + `k3d-tf-lab-agent-extra-0`), precondición del lab 07
> (`nodeSelector`, `topologySpreadConstraints` y drain selectivo entre dos workers).

---

## 1. Estado inicial

```bash
k3d node list
kubectl get nodes -o wide
# k3d-tf-lab-server-0   control-plane
# k3d-tf-lab-agent-0    worker
```

## 2. Agregar un nodo worker al cluster existente

```bash
k3d node create tf-lab-agent-extra --cluster tf-lab --role agent --wait
kubectl get nodes -w        # k3d-tf-lab-agent-extra-0: NotReady -> Ready
```

`k3d` crea **otro contenedor Docker** (`k3d-tf-lab-agent-extra-0`), le instala el
agente de k3s y lo une al server con el token del cluster. El nombre del nodo en
Kubernetes es `k3d-<nombre>-0`.

El nodo nuevo **no tiene las imágenes** que precargaste en los otros nodos. Para
evitar pulls (o trabajar offline):

```bash
docker save nginx:1.25-alpine | docker exec -i k3d-tf-lab-agent-extra-0 ctr images import -
```

## 3. Etiquetar el nodo y dirigir pods hacia él

```bash
kubectl label node k3d-tf-lab-agent-extra-0 tf.lab/nodo=extra
kubectl get nodes -L tf.lab/nodo
kubectl apply -f deploy-spread.yaml            # 6 réplicas repartidas
kubectl apply -f deploy-pin-nodo-nuevo.yaml    # 2 réplicas SOLO en el nodo nuevo
kubectl -n taskflow-add-node get pods -l app=web-pin -o wide
```

`nodeSelector: tf.lab/nodo=extra` + la etiqueta del nodo = el scheduler sólo puede
elegir ese nodo para `web-pin`.

## 4. Mantenimiento: cordon → drain → uncordon

```bash
kubectl cordon k3d-tf-lab-agent-extra-0        # Ready,SchedulingDisabled
kubectl drain k3d-tf-lab-agent-extra-0 --ignore-daemonsets --delete-emptydir-data --force
kubectl -n taskflow-add-node get pods -o wide
# web-spread se reubica en otros nodos; web-pin queda Pending (nodeSelector + cordon)
kubectl uncordon k3d-tf-lab-agent-extra-0      # web-pin vuelve a Running
```

| Operación | Efecto |
|---|---|
| `cordon` | marca el nodo `SchedulingDisabled`: no entran pods nuevos, los actuales siguen |
| `drain` | cordon + **expulsa** los pods (los controlados por Deployment/STS se recrean en otros nodos con **UID nuevo**) |
| `uncordon` | vuelve a habilitar el agendamiento |

Flags necesarios en un cluster real: `--ignore-daemonsets` (los DaemonSet no se
desalojan), `--delete-emptydir-data` (descarta datos `emptyDir`), `--force`
(permite drenar pods huérfanos sin controlador).

## 5. Verificación automática

```bash
bash soluciones/03_kubernetes/10_lab_agregar_nodo_k3d.answers.sh
```

Comprueba: el cluster suma el nodo, la etiqueta queda aplicada, `web-pin` corre
sólo ahí, el cordon se refleja en `SchedulingDisabled`, tras el drain `web-pin`
queda `Pending` y tras el uncordon vuelve a `Running` en el mismo nodo.

## 6. Limpieza

```bash
bash cleanup/03_kubernetes/10_lab_agregar_nodo_k3d.cleanup.sh
```

Borra el namespace `taskflow-add-node`, quita la etiqueta y elimina el nodo extra
con `k3d node delete k3d-tf-lab-agent-extra-0` (ojo: el lab 07 necesita dos agents;
si vas a hacerlo, dejá el nodo creado).
