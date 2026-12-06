# Solución — `05_lab_taints_y_tolerations.sh`

**Script generador:** `03/scripts/05_lab_taints_y_tolerations.sh`  
**Escenario creado en:** `/tmp/lab-k8s-taints`  
**Tema:** taint `NoSchedule`, tolerations y replanning determinista sobre agents.

**Requisitos:** `kubectl` conectado y **al menos 2 nodos sin la label** `node-role.kubernetes.io/control-plane`. El target debe estar `Ready`, ser programable y tener recursos suficientes.

---

## 1. Generar el escenario y verificar los agents

```bash
bash 03/scripts/05_lab_taints_y_tolerations.sh
cd /tmp/lab-k8s-taints
ls    # deployments.yaml

kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o wide
```

El selector negativo significa “no existe esa label”, no “la label existe con otro valor”. Para una selección reproducible:

```bash
mapfile -t AGENTS < <(kubectl get nodes \
  -l '!node-role.kubernetes.io/control-plane' --sort-by=.metadata.name \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')

(( ${#AGENTS[@]} >= 2 )) || {
  echo "Se requieren al menos 2 agents; encontrados=${#AGENTS[@]}" >&2
  exit 1
}
TARGET="${AGENTS[0]}"
echo "Target: $TARGET"
```

El generador no ejecuta `kubectl`: únicamente escribe `/tmp/lab-k8s-taints/deployments.yaml` y muestra la consigna.

---

## 2. Por qué hace falta `nodeSelector` además de toleration

Una toleration **permite** que un Pod use un nodo con un taint coincidente, pero no lo atrae ni lo obliga a ir allí. Para que la prueba no dependa de la distribución del scheduler, ambos Deployments tienen:

```yaml
nodeSelector:
  tf-lab/taints-target: "true"
```

Sólo el target elegido recibe esa label. Así:

1. antes del taint, ambos Pods deben ir al mismo agent;
2. después del taint, el Pod sin toleration no tiene otro nodo elegible;
3. el Pod con toleration sí puede replanificarse en ese mismo agent.

Si otros nodos conservan `tf-lab/taints-target=true` de una ejecución anterior, ejecutá primero el cleanup: con más de un target la prueba deja de ser determinista.

---

## 3. Marcar un agent y aplicar antes del taint

```bash
kubectl get node "$TARGET"
kubectl label node "$TARGET" tf-lab/taints-target=true --overwrite
kubectl get nodes -L tf-lab/taints-target

kubectl create ns taskflow-taints
kubectl apply -f deployments.yaml

kubectl -n taskflow-taints rollout status deployment/web-sin-toleracion --timeout=240s
kubectl -n taskflow-taints rollout status deployment/web-con-toleracion --timeout=240s
kubectl -n taskflow-taints get pods -o wide
```

Los dos Pods deben estar `Running`, `READY 1/1` y con `NODE=$TARGET`. El segundo template contiene:

```yaml
tolerations:
  - key: tf-lab/dedicated
    operator: Equal
    value: special
    effect: NoSchedule
```

Con `Equal` deben coincidir key, value y effect. El primero no tiene toleration para ese taint.

---

## 4. Aplicar el taint y comprobar que no expulsa Pods activos

```bash
kubectl taint nodes "$TARGET" tf-lab/dedicated=special:NoSchedule --overwrite
kubectl get node "$TARGET" \
  -o jsonpath='{range .spec.taints[*]}{.key}{"="}{.value}{":"}{.effect}{"\n"}{end}'
kubectl -n taskflow-taints get pods -o wide
```

**Concepto clave:** `NoSchedule` impide nuevas asignaciones de Pods que no toleran el taint, pero **no expulsa ni replanifica Pods que ya estaban activos**. Por eso los dos Pods originales siguen `Running` inmediatamente después del taint.

No hace falta drenar el nodo ni usar `NoExecute` para este ejercicio.

---

## 5. Borrar ambos Pods para forzar replanning

Guardá, si querés comparar, los UID antes de borrarlos:

```bash
kubectl -n taskflow-taints get pods \
  -o custom-columns='POD:.metadata.name,UID:.metadata.uid,NODE:.spec.nodeName'

kubectl -n taskflow-taints delete pod \
  -l 'app in (web-sin-toleracion,web-con-toleracion)' \
  --wait=true --timeout=120s
```

Los Deployments crean reemplazos. Esperá al tolerante y observá ambos:

```bash
kubectl -n taskflow-taints wait --for=condition=Ready \
  pod -l app=web-con-toleracion --timeout=240s
kubectl -n taskflow-taints get pods -o wide
```

Resultado esperado:

| Pod nuevo | Fase/estado | Nodo | Motivo |
|---|---|---|---|
| `web-sin-toleracion-...` | `Pending`, sin nodo | `<none>` | Su único nodo permitido por `nodeSelector` tiene un taint que no tolera |
| `web-con-toleracion-...` | `Running`, `1/1` | `$TARGET` | La toleration coincide con el taint |

Diagnóstico del `Pending`:

```bash
PENDING="$(kubectl -n taskflow-taints get pods \
  -l app=web-sin-toleracion --sort-by=.metadata.name \
  -o jsonpath='{.items[0].metadata.name}')"

kubectl -n taskflow-taints get pod "$PENDING" \
  -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].reason}{"\n"}{.status.conditions[?(@.type=="PodScheduled")].message}{"\n"}'
kubectl -n taskflow-taints describe pod "$PENDING" | sed -n '/Events/,$p'
```

Debe informar `Unschedulable` y, entre las razones, el taint `tf-lab/dedicated=special:NoSchedule`. No uses `rollout status` sobre el Deployment intolerante sin un timeout: no podrá completar mientras dure esta situación.

---

## 6. Quitar el taint y recuperar al intolerante

```bash
kubectl taint nodes "$TARGET" tf-lab/dedicated:NoSchedule-

kubectl -n taskflow-taints delete pod "$PENDING" --wait=true --timeout=120s
kubectl -n taskflow-taints wait --for=condition=Ready \
  pod -l app=web-sin-toleracion --timeout=240s
kubectl -n taskflow-taints get pods -o wide
```

El scheduler reintenta Pods no programables según su backoff, pero borrar el `Pending` en el lab fuerza un reemplazo inmediato y una comprobación clara. El reemplazo debe quedar `Running` en `$TARGET`; el Pod tolerante debe seguir activo, sin necesidad de recrearlo.

Estado final antes del cleanup:

- ambos Deployments con una réplica `Running` y `Ready` en el target;
- ningún taint `tf-lab/dedicated:NoSchedule` en el target;
- la label `tf-lab/taints-target=true` todavía presente para identificar qué debe limpiar el script.

---

## 7. Diferencias entre los efectos

| Effect | Pods nuevos sin toleration | Pods que ya estaban activos |
|---|---|---|
| `NoSchedule` | No se asignan al nodo | **No se expulsan** |
| `PreferNoSchedule` | El scheduler intenta evitar el nodo, pero es una preferencia blanda | No se expulsan |
| `NoExecute` | No se asignan | El controlador de taints expulsa los que no toleran el taint; `tolerationSeconds` puede limitar cuánto tiempo se permite quedarse |

No reemplaces `NoSchedule` por `PreferNoSchedule` en esta prueba: al existir un único nodo compatible con el `nodeSelector`, una preferencia blanda podría permitir igualmente la asignación del Pod intolerante. `NoExecute` cambiaría el experimento porque sí puede expulsar los Pods activos.

---

## 8. Respuesta ejecutable

Desde la raíz del repositorio:

```bash
bash 03/soluciones/05_lab_taints_y_tolerations.answers.sh
```

La respuesta exige dos agents, selecciona un único target, verifica el estado inicial, conserva evidencia de los UID antes/después, borra exactamente los dos Pods originales, espera `Pending/Unschedulable` y `Running`, quita el taint y deja ambos Deployments sanos. No drena nodos ni elimina labels/taints ajenos.

---

## 9. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `found 0 agents` o sólo aparece el control-plane | El clúster no cumple el requisito | Usar un clúster con al menos 2 nodos sin la label de control-plane |
| Ambos Pods quedan `Pending` desde el inicio | Falta la label, el target no está `Ready`/es programable, faltan recursos o hay otros taints | Revisar `get/describe node`, `describe pod` y eventos |
| El intolerante se programa en otro nodo | Otro nodo tiene `tf-lab/taints-target=true` | Limpiar la marca anterior y dejar un único target |
| El tolerante también queda `Pending` | Key/value/effect no coinciden, hay otro taint o admission alteró el template | Comparar el taint con la toleration y revisar todos los eventos |
| Se espera expulsión al aplicar `NoSchedule` | Confusión con `NoExecute` | Borrar los Pods para observar el scheduling de los reemplazos |
| El intolerante queda `Running` después del taint | Es el Pod antiguo, todavía no se forzó replanning | Comprobar UID y borrar los dos Pods originales |
| Se usó `Exists` y no coincide el value | `Equal` exige key/value/effect | Mantener `operator: Equal`, `value: special`, `effect: NoSchedule` |
| Se cree que toleration equivale a afinidad | Una toleration sólo habilita | Conservar el `nodeSelector` del lab |
| El Pending tarda en recuperarse | Backoff del scheduler | Para el lab, borrar el Pending después de quitar el taint |
| El cleanup modifica demasiado | Borrar todas las labels/taints o drenar sería destructivo | Usar el cleanup incluido: quita sólo la marca y el taint exacto del lab |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/05_lab_taints_y_tolerations.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 05_lab_taints_y_tolerations
```

## 10. Limpieza

Desde la raíz del repositorio:

```bash
bash 03/cleanup/05_lab_taints_y_tolerations.cleanup.sh
```

El cleanup es idempotente y espera la eliminación de `taskflow-taints`. Sólo en nodos con `tf-lab/taints-target=true` quita el taint exacto `tf-lab/dedicated=special:NoSchedule` y esa label; conserva cualquier otra label o taint. Finalmente borra `/tmp/lab-k8s-taints`.
