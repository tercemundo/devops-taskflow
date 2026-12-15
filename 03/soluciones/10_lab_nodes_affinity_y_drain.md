# Solución — `07_lab_nodes_affinity_y_drain.sh`

**Script generador:** `03/scripts/07_lab_nodes_affinity_y_drain.sh`  
**Escenario creado en:** `/tmp/lab-k8s-nodes`  
**Namespace:** `taskflow-nodes`  
**Tema:** `nodeSelector`, distribución por hostname y `cordon`/`drain` selectivo.

**Requisitos:** `kubectl` con permisos para nodos y **dos agents** `Ready`,
schedulable, sin taints `NoSchedule`/`NoExecute` y con valores distintos de
`kubernetes.io/hostname`.

> El drain de esta solución está acotado por `--pod-selector=lab=taskflow-nodes`.
> No se debe quitar ese selector: es lo que evita expulsar cargas ajenas.

---

## 1. Generar el escenario

```bash
bash 03/scripts/07_lab_nodes_affinity_y_drain.sh
cd /tmp/lab-k8s-nodes
ls     # web-pin.yaml  web-spread.yaml
```

El generador sólo escribe manifiestos en `/tmp`. Los dos Deployments comparten la
label de Pod `lab: taskflow-nodes`, que luego delimita el drain.

| Deployment | Réplicas | Ubicación permitida |
|---|---:|---|
| `web-pin` | 2 | Nodos con `tf-lab/pin=target` |
| `web-spread` | 4 | Nodos con `tf-lab/worker=true`, distribuidos por `kubernetes.io/hostname` |

---

## 2. Elegir dos agents sanos y schedulable

Listar los nodos que no tienen rol control-plane/master:

```bash
kubectl get nodes \
  -l '!node-role.kubernetes.io/control-plane,!node-role.kubernetes.io/master' \
  -o custom-columns='NAME:.metadata.name,READY:.status.conditions[?(@.type=="Ready")].status,UNSCHEDULABLE:.spec.unschedulable,TAINT_EFFECTS:.spec.taints[*].effect'
```

En algunas distribuciones los agents aparecen con `ROLES=<none>`; por eso la
clasificación no depende de una label de rol `agent`. Elegir dos nodos con:

- condición `Ready=True`;
- `.spec.unschedulable` vacío o `false`;
- sin taints `NoSchedule` ni `NoExecute`;
- labels `kubernetes.io/hostname` presentes y diferentes.

```bash
NODE_A=<nombre-del-primer-agent>
NODE_B=<nombre-del-segundo-agent>

kubectl get node "$NODE_A" "$NODE_B" \
  -o custom-columns='NAME:.metadata.name,HOSTNAME:.metadata.labels.kubernetes\.io/hostname,UNSCHEDULABLE:.spec.unschedulable'
```

**Si un agent ya está cordoned, no comenzar.** Puede ser mantenimiento de otra
persona. Este lab no debe adoptar ese nodo ni revertir un cordon que no creó. La
respuesta ejecutable aborta durante el preflight, antes de crear labels o recursos,
si detecta agents cordoned.

También conviene confirmar que no haya labels `tf-lab/*` de una ejecución anterior
en otros nodos. La respuesta automática las detecta y pide ejecutar el cleanup en
lugar de borrarlas sin confirmación.

---

## 3. Etiquetar sólo A y B, crear namespace y aplicar

```bash
kubectl label node "$NODE_A" tf-lab/worker=true --overwrite
kubectl label node "$NODE_B" tf-lab/worker=true --overwrite
kubectl label node "$NODE_A" tf-lab/pin=target --overwrite

kubectl create ns taskflow-nodes
kubectl apply -f web-pin.yaml
kubectl apply -f web-spread.yaml

kubectl -n taskflow-nodes rollout status deployment/web-pin --timeout=300s
kubectl -n taskflow-nodes rollout status deployment/web-spread --timeout=300s
```

No se etiqueta el control-plane ni ningún otro worker. En una repetición de la
respuesta automática se quita `tf-lab/pin` de B antes de comenzar, para volver a
la baseline “pin sólo en A”.

---

## 4. Verificar pin en A y spread 2/2 sin contar `Terminating`

Durante rollouts y drains puede convivir un Pod viejo `Terminating` con su
reemplazo. Para observar y contar sólo objetos activos, este filtro go-template
excluye cualquier Pod con `metadata.deletionTimestamp`:

```bash
ACTIVE_PODS='{{range .items}}{{if not .metadata.deletionTimestamp}}{{.metadata.name}}{{"\t"}}{{with .spec.nodeName}}{{.}}{{end}}{{"\t"}}{{.metadata.uid}}{{"\t"}}{{.status.phase}}{{"\n"}}{{end}}{{end}}'

kubectl -n taskflow-nodes get pods -l lab=taskflow-nodes \
  -o go-template="$ACTIVE_PODS"
```

Las columnas son `NAME`, `NODE`, `UID` y `PHASE`. Un Pod `Pending` todavía puede
tener `NODE` vacío.

Función de conteo basada en ese mismo filtro:

```bash
count_on_node() {
  local selector="$1" node="$2"
  kubectl -n taskflow-nodes get pods -l "$selector" \
    -o go-template="$ACTIVE_PODS" \
    | awk -F '\t' -v node="$node" '$2 == node {n++} END {print n + 0}'
}

printf 'pin en A: %s\n'   "$(count_on_node app=web-pin "$NODE_A")"     # 2
printf 'pin en B: %s\n'   "$(count_on_node app=web-pin "$NODE_B")"     # 0
printf 'spread en A: %s\n' "$(count_on_node app=web-spread "$NODE_A")" # 2
printf 'spread en B: %s\n' "$(count_on_node app=web-spread "$NODE_B")" # 2
```

La respuesta ejecutable además comprueba el total activo (`2` para pin y `4` para
spread), de modo que Pods en un tercer nodo o duplicados no pasen desapercibidos.

Guardar los UID de los dos Pods pin antes del drain:

```bash
PIN_UIDS_BEFORE="$(kubectl -n taskflow-nodes get pods -l app=web-pin \
  -o go-template="$ACTIVE_PODS" \
  | awk -F '\t' -v node="$NODE_A" '$2 == node {print $3}' | sort -u)"
printf '%s\n' "$PIN_UIDS_BEFORE"
```

---

## 5. Mover la label pin de A a B

```bash
kubectl label node "$NODE_A" tf-lab/pin-
kubectl label node "$NODE_B" tf-lab/pin=target --overwrite
```

Cambiar una label de nodo **no desaloja** los Pods que ya estaban corriendo allí.
`nodeSelector` participa al programar Pods nuevos; los dos Pods pin existentes
siguen temporalmente en A. Sus reemplazos, cuando sean necesarios, sólo podrán
programarse en B porque ahora es el único nodo con `tf-lab/pin=target`.

---

## 6. Drain selectivo de A

Ejecutar exactamente este alcance:

```bash
kubectl drain "$NODE_A" \
  --pod-selector='lab=taskflow-nodes' \
  --ignore-daemonsets \
  --delete-emptydir-data \
  --force \
  --grace-period=5 \
  --timeout=120s
```

Significado de las opciones:

| Opción | Función en este lab |
|---|---|
| `--pod-selector=lab=taskflow-nodes` | **Limita la selección a los Pods de los dos Deployments del lab** |
| `--ignore-daemonsets` | No intenta desalojar DaemonSets; no significa que borre sus Pods |
| `--delete-emptydir-data` | Permite continuar aunque un Pod seleccionado use `emptyDir`, asumiendo pérdida de esos datos |
| `--force` | Permite procesar incluso Pods seleccionados sin controlador; los de este lab sí tienen Deployment/ReplicaSet |
| `--grace-period=5` | Concede cinco segundos de terminación ordenada |
| `--timeout=120s` | Acota la espera del comando |

`drain` primero marca A como unschedulable y después desaloja los Pods seleccionados.
Los Pods de otras aplicaciones, que no tienen `lab=taskflow-nodes`, no se expulsan.
Como consecuencia, este comando selectivo **no deja necesariamente vacío el nodo**:
esa es justamente la diferencia con un drain administrativo completo.

---

## 7. Comprobar el resultado antes de `uncordon`

Esperar el Deployment pin y repetir los conteos activos:

```bash
kubectl -n taskflow-nodes rollout status deployment/web-pin --timeout=240s

printf 'pin en A: %s\n' "$(count_on_node app=web-pin "$NODE_A")" # 0
printf 'pin en B: %s\n' "$(count_on_node app=web-pin "$NODE_B")" # 2
printf 'Pods activos del lab en A: %s\n' \
  "$(count_on_node lab=taskflow-nodes "$NODE_A")"                  # 0

kubectl -n taskflow-nodes get pods -l lab=taskflow-nodes \
  -o go-template="$ACTIVE_PODS"
```

No hacer `rollout status` de `web-spread` como requisito en este punto. Mientras A
está cordoned, sus reemplazos pueden quedar `Pending`: programar más réplicas en B
podría violar `maxSkew: 1` con `DoNotSchedule`. Esto no impide verificar el objetivo
principal: pin tiene dos réplicas en B y no quedan Pods activos del lab en A.

Comparar UID para demostrar la recreación:

```bash
PIN_UIDS_AFTER="$(kubectl -n taskflow-nodes get pods -l app=web-pin \
  -o go-template="$ACTIVE_PODS" \
  | awk -F '\t' -v node="$NODE_B" '$2 == node {print $3}' | sort -u)"

printf 'Antes:\n%s\nAhora:\n%s\n' "$PIN_UIDS_BEFORE" "$PIN_UIDS_AFTER"
comm -12 \
  <(printf '%s\n' "$PIN_UIDS_BEFORE" | sort -u) \
  <(printf '%s\n' "$PIN_UIDS_AFTER" | sort -u)
# Salida vacía: ningún UID viejo sobrevive como Pod activo en B.
```

El ReplicaSet crea Pods nuevos en B. Kubernetes **no migra el mismo objeto Pod**:
cambia el UID, normalmente cambia el nombre y la IP, y el Pod viejo es eliminado.

Finalmente, devolver A a schedulable:

```bash
kubectl uncordon "$NODE_A"
kubectl get node "$NODE_A" \
  -o jsonpath='{.spec.unschedulable}{"\n"}'   # vacío o false
```

Después del uncordon, los Pods `Pending` de `web-spread` pueden programarse en A.
Eso no contradice la verificación anterior, realizada mientras A estaba cordoned.
Topology spread tampoco reubica automáticamente Pods que ya están `Running`.

---

## 8. Conceptos clave

### `cordon` vs `drain`

| Operación | Marca unschedulable | Desaloja Pods existentes |
|---|---|---|
| `kubectl cordon NODE` | Sí | No |
| `kubectl drain NODE` | Sí | Sí, según sus filtros y opciones |
| `kubectl uncordon NODE` | La quita | No recrea ni reubica Pods |

### `nodeSelector`

Es la forma más simple de afinidad obligatoria: exige igualdad exacta entre pares
clave/valor del Pod y del nodo. En este ejercicio no hace falta `nodeAffinity`.
Ni `nodeSelector` ni `nodeAffinity` desalojan Pods cuando cambian las labels de un
nodo; se evalúan al programar.

### `topologySpreadConstraints`

```yaml
maxSkew: 1
topologyKey: kubernetes.io/hostname
whenUnsatisfiable: DoNotSchedule
matchLabelKeys:
  - pod-template-hash
```

- **Dominio:** cada valor de `kubernetes.io/hostname` representa un nodo.
- **`maxSkew: 1`:** la diferencia permitida entre dominios elegibles es como máximo
  una réplica, según el cálculo del scheduler.
- **`DoNotSchedule`:** si no hay ubicación que respete la restricción, el Pod queda
  `Pending`; no se relaja la regla.
- **`matchLabelKeys: pod-template-hash`:** cada ReplicaSet calcula el spread de su propia
  revisión. Sin esta key, los Pods de una revisión anterior pueden participar del cálculo
  durante un rolling update y dejar una distribución desigual cuando se eliminan.
- **No es un rebalancer:** actúa al programar, no mueve réplicas que ya corren.

### Drain y recreación

`drain` no “mueve” procesos ni objetos. Desaloja el Pod seleccionado; el Deployment,
mediante su ReplicaSet, repone el número deseado creando otro Pod en un nodo apto.
La comparación de UID es la prueba directa.

---

## 9. Respuesta ejecutable

```bash
bash 03/soluciones/07_lab_nodes_affinity_y_drain.answers.sh
```

La respuesta:

1. ejecuta el setup si faltan YAML;
2. valida agents antes de modificar nada;
3. elige `NODE_A` y `NODE_B` ordenadamente;
4. guarda en `/tmp/lab-k8s-nodes` qué nodos seleccionó;
5. aplica y verifica las distribuciones iniciales;
6. mueve el pin y ejecuta el drain con el selector obligatorio;
7. comprueba pin en B, ausencia de Pods activos del lab en A y UID nuevos;
8. hace `uncordon` de A.

Si una ejecución se interrumpe mientras A está cordoned, su mecanismo de salida
intenta revertirlo. También deja un marcador local para que el cleanup pueda
restaurar específicamente ese nodo sin adivinar ni tocar cordons ajenos.

---

## 10. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| Todos los Pods quedan `Pending` al inicio | Faltan labels o se etiquetó otro nodo | Revisar `tf-lab/pin` y `tf-lab/worker` en A/B |
| `web-spread` no queda 2/2 | Hay un tercer nodo con la label worker o faltan dominios hostname | Quitar marcas viejas con el cleanup y validar A/B |
| Un agent estaba cordoned | Puede ser mantenimiento ajeno | No comenzar ni hacer uncordon; consultar al responsable |
| El drain expulsa cargas ajenas | Se omitió o cambió `--pod-selector` | Usar exactamente `lab=taskflow-nodes` |
| Parece que hay más réplicas | Se contaron Pods viejos `Terminating` | Usar el go-template que excluye `deletionTimestamp` |
| `web-spread` tiene reemplazos `Pending` durante el drain | `DoNotSchedule` protege `maxSkew=1` mientras A no es elegible | Es esperable; verificar pin y luego hacer uncordon A |
| Se esperaba conservar el mismo UID | Un drain no migra Pods | Comparar UID: el controlador crea reemplazos |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/07_lab_nodes_affinity_y_drain.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 07_lab_nodes_affinity_y_drain
```

## 11. Limpieza

```bash
bash 03/cleanup/07_lab_nodes_affinity_y_drain.cleanup.sh
```

El cleanup es idempotente y:

- borra `taskflow-nodes` esperando que el namespace desaparezca;
- hace `uncordon` sólo si existe un cordon pendiente registrado por este lab;
- quita únicamente `tf-lab/pin` y `tf-lab/worker` en los nodos identificados;
- no toca taints, otras labels ni otros nodos;
- elimina `/tmp/lab-k8s-nodes` con una guarda de ruta exacta.

Si el clúster no está disponible y hay un cordon del lab pendiente, conserva el
directorio de estado en lugar de perder la referencia necesaria para revertirlo.
