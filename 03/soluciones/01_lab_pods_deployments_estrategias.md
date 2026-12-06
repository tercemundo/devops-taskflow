# Solución — `01_lab_pods_deployments_estrategias.sh`

**Script generador:** `03/scripts/01_lab_pods_deployments_estrategias.sh`
**Escenario creado en:** `/tmp/lab-k8s-workloads`
**Tema:** Pods, Deployments, `RollingUpdate`, inspección de eventos, `rollout undo` y despliegue **Canary**.

**Requisitos:** cluster (`minikube`, `kind`, `k3s`...) y `kubectl` conectado.

```bash
kubectl version --client
kubectl cluster-info
```

---

## 1. Generar el escenario

```bash
bash 03/scripts/01_lab_pods_deployments_estrategias.sh
cd /tmp/lab-k8s-workloads
ls        # deployment-v1.yaml  deployment-canary.yaml
```

---

## 2. Paso 1 — namespace

```bash
kubectl create ns taskflow-lab
kubectl get ns taskflow-lab
```

---

## 3. Paso 2 — desplegar v1 y observar los Pods

```bash
kubectl apply -f deployment-v1.yaml
kubectl -n taskflow-lab get deploy
kubectl -n taskflow-lab get pods -o wide
kubectl -n taskflow-lab get rs
```

Esperar a los 3 réplicas listas:

```bash
kubectl -n taskflow-lab rollout status deployment/taskflow-web --timeout=120s
kubectl -n taskflow-lab get pods
```

```
NAME                             READY   STATUS    RESTARTS   AGE
taskflow-web-5f7c9d8b4-2xk9p     1/1     Running   0          30s
taskflow-web-5f7c9d8b4-7qm4t     1/1     Running   0          30s
taskflow-web-5f7c9d8b4-9lwzd     1/1     Running   0          30s
```

Filtrar por label (preparado para el paso Canary):

```bash
kubectl -n taskflow-lab get pods -l app=taskflow-web -L version,track
kubectl -n taskflow-lab get deploy taskflow-web -o yaml | grep -A6 strategy
```

---

## 4. Paso 3 — inspección

```bash
POD=$(kubectl -n taskflow-lab get pods -l app=taskflow-web -o jsonpath='{.items[0].metadata.name}')

kubectl -n taskflow-lab describe pod $POD
```

Qué mirar en el `describe`:

- **Events** (abajo de todo): `Scheduled`, `Pulling`, `Created`, `Started`
- **Containers → Limits/Requests**: `cpu 50m/100m`, `memory 64Mi/128Mi`
- **Readiness**: este manifiesto **no define una sonda**; `Ready` sólo refleja que el contenedor arrancó

Eventos recientes del namespace y del pod:

```bash
kubectl -n taskflow-lab get events --sort-by=.lastTimestamp | tail -15
kubectl -n taskflow-lab describe pod $POD | sed -n '/Events/,$p'
```

Verificación de consumo real (Scheduler y QoS):

```bash
kubectl -n taskflow-lab top pod 2>/dev/null || echo "(instalá metrics-server)"
kubectl -n taskflow-lab describe deploy taskflow-web | grep -A5 'Limits\|Requests'
```

---

## 5. Paso 4 — Rolling Update a `nginx:1.27-alpine`

```bash
kubectl -n taskflow-lab set image deployment/taskflow-web nginx=nginx:1.27-alpine
kubectl -n taskflow-lab rollout status deployment/taskflow-web
```

Ver cómo se crean/reemplazan RéplicaSets (`maxSurge: 1`, `maxUnavailable: 0` →
**nunca** hay menos de 3 pods disponibles):

```bash
kubectl -n taskflow-lab get rs -w
```

En otra terminal:

```bash
kubectl -n taskflow-lab get pods -w
```

```
taskflow-web-5f7c9d8b4-...   Terminating
taskflow-web-6b8d4e9f1-...   ContainerCreating → Running   ← nuevo RS (v2)
```

Estado e historial:

```bash
kubectl -n taskflow-lab rollout history deployment/taskflow-web
kubectl -n taskflow-lab get deploy taskflow-web -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
# → nginx:1.27-alpine
```

---

## 6. Paso 5 — despliegue roto + rollback

```bash
kubectl -n taskflow-lab set image deployment/taskflow-web nginx=nginx:1.99-no-existe
```

**Observar el fallo** (con timeout del cliente para no quedar colgado):

```bash
kubectl -n taskflow-lab rollout status deployment/taskflow-web --timeout=30s || true
```

Ese timeout sólo deja de esperar `kubectl`; **no** demuestra que el Deployment haya
registrado `ProgressDeadlineExceeded`. La condición del controlador tiene, por defecto,
un plazo de 600 s y no hace falta esperarla para diagnosticar el error de imagen.

Diagnóstico:

```bash
kubectl -n taskflow-lab get pods
# → el Pod nuevo queda ImagePullBackOff / ErrImagePull

kubectl -n taskflow-lab describe pod <pod-nuevo> | sed -n '/Events/,$p'
# → Failed to pull image "nginx:1.99-no-existe": not found / manifest unknown

kubectl -n taskflow-lab get rs
# Con maxSurge=1 y maxUnavailable=0, el RS roto suele quedar Desired=1,
# Available=0; el RS anterior conserva sus 3 réplicas disponibles.
```

**Rollback:**

```bash
kubectl -n taskflow-lab rollout undo deployment/taskflow-web
kubectl -n taskflow-lab rollout status deployment/taskflow-web
kubectl -n taskflow-lab get pods -l app=taskflow-web -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.containers[0].image}{"\n"}{end}'
# → todas con nginx:1.27-alpine
kubectl -n taskflow-lab rollout history deployment/taskflow-web
```

Como **alternativa** al rollback anterior se puede indicar una revisión concreta. No la
ejecutes además del flujo principal: en este ejemplo la revisión 1 usa `nginx:1.25-alpine`
y cambiaría el estado final esperado.

```bash
kubectl -n taskflow-lab rollout undo deployment/taskflow-web --to-revision=1
```

---

## 7. Paso 6 — despliegue Canary (75% v1 / 25% v2)

```bash
kubectl apply -f deployment-canary.yaml
kubectl -n taskflow-lab get deploy,pods -o wide
kubectl -n taskflow-lab get pods -l app=taskflow-web -L version,track
```

```
NAME                                READY   TRACK      VERSION
taskflow-web-xxxxx (v1)             1/1     <none>     v1     ← 3 réplicas
taskflow-web-canary-yyyyy (v2)      1/1     canary     v2     ← 1 réplica
```

### Service ClusterIP que balancea a ambas

```bash
cat > service-taskflow.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: taskflow-web-svc
  namespace: taskflow-lab
spec:
  type: ClusterIP
  selector:
    app: taskflow-web        # ✅ label común a AMBOS deployments
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF

kubectl apply -f service-taskflow.yaml
```

### Comprobar los endpoints (3 + 1 = 4 IPs)

```bash
kubectl -n taskflow-lab get svc taskflow-web-svc
kubectl -n taskflow-lab get endpoints taskflow-web-svc
```

```
NAME                 ENDPOINTS                                 PORTS
taskflow-web-svc     10.244.0.5:80,10.244.0.6:80,10.244.0.7:80 + 10.244.0.8:80
```

**Por qué es 75/25 nominal:** el `Service` tiene 3 endpoints estables y 1 canary, sin
pesos. Eso da una proporción estadística esperada de nuevas conexiones, **no una garantía
de exactamente 75/25 requests**: influyen el modo de kube-proxy, las conexiones
persistentes y el tamaño de la muestra.

No usamos códigos HTTP ni el header `Server` para validar el reparto: no identifican el
Deployment y, después del Rolling Update, estable y canary usan la misma imagen
`nginx:1.27-alpine`. La verificación válida en este lab es la cantidad y procedencia de
los endpoints:

```bash
kubectl -n taskflow-lab get endpointslice \
  -l kubernetes.io/service-name=taskflow-web-svc -o yaml
# Cada endpoint Ready tiene targetRef.name con el Pod al que pertenece.
```

Para ponderación exacta o progresiva hacen falta mecanismos como Gateway API
(`HTTPRoute.backendRefs[].weight`), Ingress canary, una service mesh o **Argo Rollouts**.
`internalTrafficPolicy` y `externalTrafficPolicy` de un Service core no asignan pesos.

### Escalar el canary a 0 (apagarlo)

```bash
kubectl -n taskflow-lab scale deploy/taskflow-web-canary --replicas=0
# o desactivarlo del balanceo sacando el selector compartido:
# kubectl -n taskflow-lab delete deploy taskflow-web-canary
```

---

## 8. Resumen de la estrategia

| Paso | Comando | Qué probar |
|---|---|---|
| Crear | `kubectl apply -f deployment-v1.yaml` | 3 Pods, RS, labels |
| Inspeccionar | `describe pod`, `get events` | Events, limits, scheduler |
| Actualizar | `set image ...` | RollingUpdate sin downtime (`maxUnavailable: 0`) |
| Romper | `set image ...:1.99-no-existe` | `ImagePullBackOff` conservando 3 réplicas disponibles |
| Volver | `rollout undo` | Imagen y réplicas originales |
| Canary | `deployment-canary.yaml` + `Service` | 75/25 nominal por número de endpoints |

---

## 9. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `No resources found` | Namespace equivocado | Siempre `-n taskflow-lab` |
| `rollout status` queda colgado | Imagen inexistente esperando pull | `--timeout=90s` y luego `rollout undo` |
| El Service no balancea al canary | Selector con `track: canary` o `version` | El selector debe ser **sólo** `app: taskflow-web` |
| Pods en `Pending` | Sin recursos en el cluster | `describe pod` → Events: `Insufficient cpu` |
| `resource not found` al aplicar | Namespace `taskflow-lab` no creado | `kubectl create ns taskflow-lab` primero |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/01_lab_pods_deployments_estrategias.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 01_lab_pods_deployments_estrategias
```

## 10. Limpieza

Desde la raíz del repositorio:

```bash
bash 03/cleanup/01_lab_pods_deployments_estrategias.cleanup.sh
```

El cleanup es idempotente y borra únicamente `taskflow-lab` y
`/tmp/lab-k8s-workloads`.
