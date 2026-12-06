# Solución — `06_lab_grafana_dashboards_como_codigo.sh`

**Script generador:** `scripts/11_observabilidad/06_lab_grafana_dashboards_como_codigo.sh`  
**Escenario creado en:** `/tmp/lab-observabilidad-grafana`  
**Namespace propio:** `taskflow-obs-dashboards`  
**Dashboard:** UID `taskflow-obs06`, título `TaskFlow Obs06 - RPS y errores HTTP`  
**Tema:** provisioning por ConfigMap, sidecar, datasource por UID y validación GitOps.

**Requisitos:** `kubectl`, `python3`, `base64`, Prometheus Operator y el stack compartido:

- Grafana: `monitoring/monitoring-grafana:80`.
- Prometheus: `monitoring/monitoring-kube-prometheus-prometheus:9090`.
- Secret `monitoring/monitoring-grafana`, claves `admin-user` y `admin-password`.
- Sidecar de dashboards que observa ConfigMaps de **todos** los namespaces con
  `grafana_dashboard: "1"`.

```bash
kubectl cluster-info
kubectl -n monitoring get svc monitoring-grafana monitoring-kube-prometheus-prometheus
kubectl get crd servicemonitors.monitoring.coreos.com
```

No se crea un datasource nuevo ni se modifica la configuración del stack.

---

## 1. Generar el escenario

```bash
bash scripts/11_observabilidad/06_lab_grafana_dashboards_como_codigo.sh
cd /tmp/lab-observabilidad-grafana
ls
# app.yaml  dashboard.json
```

`app.yaml` contiene Namespace, Deployment, Service y ServiceMonitor. La app usa sólo la
biblioteca estándar de Python, expone `/metrics` y genera una request interna por segundo;
una de cada cinco devuelve HTTP 500. Por eso hay datos reales sin `pip`, loadgen externo ni
tráfico desde la máquina local.

Métrica principal:

```text
taskflow_obs06_http_requests_total{path="/tasks",status="200"} 40
taskflow_obs06_http_requests_total{path="/tasks",status="500"} 10
```

Los números anteriores son ilustrativos: los checks evalúan tasas numéricas positivas, no
esos conteos exactos. El ServiceMonitor tiene `release: monitoring`, selecciona el Service
propio y scrapea cada 10 segundos.

---

## 2. Aplicar app y ServiceMonitor

```bash
kubectl apply -f app.yaml
kubectl -n taskflow-obs-dashboards rollout status deployment/taskflow-obs06-app --timeout=240s
kubectl -n taskflow-obs-dashboards get deploy,pods,svc,servicemonitor
```

Una sonda `/health` controla readiness. `/metrics` no incrementa los contadores de la ruta
de negocio, de modo que el scrape no infla artificialmente RPS ni error rate.

---

## 3. Dashboard JSON como código

El archivo versionable tiene:

- `uid: "taskflow-obs06"`, estable y específico del ejercicio;
- título propio, tags y dos paneles `timeseries`;
- placeholder `__PROMETHEUS_UID__` en el datasource de paneles y targets;
- intervalo `now-15m` y refresco de 10 segundos.

Panel 1 — requests por segundo:

```promql
sum(rate(taskflow_obs06_http_requests_total[1m]))
```

Panel 2 — porcentaje de errores 5xx:

```promql
100 * sum(rate(taskflow_obs06_http_requests_total{status=~"5.."}[1m]))
/
sum(rate(taskflow_obs06_http_requests_total[1m]))
```

El UID del dashboard debe ser estable; el UID del datasource es específico del entorno.
Por eso no se adivina `prometheus`, `PBFA97...` ni otro valor: se descubre mediante la API
autenticada `/api/datasources`, prefiriendo el Prometheus default y luego uno llamado
`Prometheus`. La respuesta ejecutable reemplaza el placeholder de forma estructural con
`json.load`/`json.dump` y crea `dashboard.rendered.json`.

> Provisionar un datasource con un UID estable también es una buena estrategia GitOps. Si
> ya existiera esa convención, se usaría ese UID conocido; aquí se respeta el datasource
> actual sin duplicarlo.

---

## 4. Helper propio y manejo seguro del Secret

La solución usa `taskflow-obs06-api`, un Pod Python en el namespace propio. No deja un
`port-forward` persistente ni ejecuta clientes dentro de los Pods compartidos.

```bash
kubectl -n taskflow-obs-dashboards run taskflow-obs06-api \
  --image=python:3.12-alpine --restart=Never \
  --command -- sh -c 'sleep 21600'
kubectl -n taskflow-obs-dashboards wait --for=condition=Ready pod/taskflow-obs06-api --timeout=180s
```

La lectura del Secret se hace hacia variables y nunca hacia la salida:

```bash
set +x
GRAFANA_USER="$(kubectl -n monitoring get secret monitoring-grafana \
  -o jsonpath='{.data.admin-user}' | base64 -d)"
GRAFANA_PASSWORD="$(kubectl -n monitoring get secret monitoring-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d)"
# No echo/printf de estas variables, no set -x y no get secret -o yaml.
```

La función `api_get` de la respuesta ejecutable envía usuario y contraseña por **stdin** al
Python del helper. Éste construye el header Basic en memoria; las credenciales no aparecen
en argumentos, URLs, archivos, respuestas ni logs. Después de las llamadas autenticadas:

```bash
unset GRAFANA_USER GRAFANA_PASSWORD
```

Endpoints usados:

| Endpoint | Objetivo |
|---|---|
| `GET /api/health` | Polling de salud y validación `database=ok` |
| `GET /api/datasources` | Elegir un datasource `type=prometheus` con UID actual |
| `GET /api/dashboards/uid/taskflow-obs06` | Polling hasta que el sidecar provisiona |
| Prometheus `GET /api/v1/query` | Validar datos numéricos de ambos PromQL |

Los archivos de respuesta guardados en `/tmp` contienen JSON de salud, dashboard o métricas,
**no credenciales**. Los mensajes del script muestran sólo resultados y valores no sensibles.

---

## 5. Crear el ConfigMap que observa el sidecar

Con `dashboard.rendered.json` ya generado:

```bash
kubectl -n taskflow-obs-dashboards create configmap taskflow-obs06-dashboard \
  --from-file=taskflow-obs06.json=dashboard.rendered.json \
  --dry-run=client -o yaml \
  | kubectl label --local=true -f - grafana_dashboard=1 -o yaml \
  | kubectl apply -f -

kubectl -n taskflow-obs-dashboards get configmap taskflow-obs06-dashboard --show-labels
```

Lo esencial es:

```yaml
metadata:
  name: taskflow-obs06-dashboard
  namespace: taskflow-obs-dashboards
  labels:
    grafana_dashboard: "1"
data:
  taskflow-obs06.json: |
    { ...dashboard JSON... }
```

El nombre del archivo dentro de `data` termina en `.json`. El valor de la label es la cadena
`"1"`, no un booleano. Como el sidecar vigila todos los namespaces, el ConfigMap puede vivir
junto a la app y ser eliminado con su ciclo de vida.

---

## 6. Polling y verificaciones del dashboard

Aplicar el ConfigMap sólo confirma que Kubernetes guardó el origen. El sidecar necesita un
ciclo de sincronización para escribir/recargar el dashboard. Hay que consultar con polling:

```text
GET http://monitoring-grafana.monitoring.svc.cluster.local/api/dashboards/uid/taskflow-obs06
```

La respuesta ejecutable hace reintentos durante 180 segundos y valida conjuntamente:

1. HTTP exitoso y JSON decodificable.
2. `dashboard.uid == "taskflow-obs06"`.
3. `dashboard.title == "TaskFlow Obs06 - RPS y errores HTTP"`.
4. Exactamente dos paneles.
5. UID del datasource correcto en cada panel y target.
6. Un `expr` PromQL no vacío por panel.

No basta con buscar el título en el ConfigMap: la verificación se hace contra Grafana, que
es el consumidor real del provisioning.

---

## 7. Validar datos PromQL mínimos

La app y el dashboard pueden estar correctos pero aún no tener muestras suficientes para
`rate[1m]`. La respuesta consulta el Service Prometheus desde el mismo helper y hace polling
hasta 240 segundos por consulta.

Para cada resultado instantáneo exige:

- `status == "success"`;
- `data.resultType == "vector"`;
- al menos un `result`;
- conversión del valor con `float(...)`;
- número finito, no `NaN` ni `+Inf`;
- valor positivo para RPS y para el error rate generado por el 20 % de HTTP 500.

Ejemplo de consulta directa (sin port-forward), una vez creado un helper con `curl`:

```bash
kubectl -n taskflow-obs-dashboards exec <helper-curl> -- \
  curl -sS -G http://monitoring-kube-prometheus-prometheus.monitoring.svc.cluster.local:9090/api/v1/query \
  --data-urlencode 'query=sum(rate(taskflow_obs06_http_requests_total[1m]))'
```

La respuesta incluida no requiere ese segundo helper: reutiliza `taskflow-obs06-api` con
`urllib` y valida ambos resultados automáticamente.

---

## 8. Ejecutar la respuesta completa

Desde la raíz del repositorio:

```bash
bash soluciones/11_observabilidad/06_lab_grafana_dashboards_como_codigo.answers.sh
```

El flujo es: app ready → helper ready → credenciales ocultas → `/api/health` → UID actual
→ JSON renderizado → ConfigMap etiquetado → polling del dashboard → polling de RPS y error
rate → checks finales. No ejecuta cleanup ni borra recursos de otros ejercicios.

---

## 9. Cómo funciona el provisioning y su eliminación

1. El ConfigMap etiquetado es la **fuente declarativa** del dashboard.
2. El sidecar descubre ese ConfigMap por `grafana_dashboard: "1"`.
3. Entrega el JSON al mecanismo de provisioning de Grafana.
4. Grafana lo expone bajo el UID `taskflow-obs06`.
5. Al actualizar el ConfigMap, una sincronización posterior actualiza el dashboard.
6. Al borrar **ese ConfigMap**, el sidecar retira el archivo/provisioning asociado y Grafana
   elimina ese dashboard en su ciclo de reconciliación.

La eliminación puede tardar un ciclo; no es necesario ni recomendable borrar dashboards por
API. El cleanup usa el nombre y namespace exactos, nunca:

```bash
# NO HACER: afectaría dashboards ajenos que comparten la label.
kubectl delete configmap -A -l grafana_dashboard=1
```

Tampoco se tocan datasources: la label `grafana_datasource: "1"` pertenece a otro tipo de
provisioning y no es necesaria para este lab.

---

## 10. Tamaño de ConfigMaps y GitOps

### Límites prácticos

Un ConfigMap no es un repositorio de artefactos ilimitado: su tamaño está acotado (el límite
habitual es aproximadamente **1 MiB**, además de límites de request de etcd/apiserver). Un
JSON grande, muchos paneles o contenido embebido puede impedir crearlo o actualizarlo.

- Mantené un dashboard por archivo/ConfigMap cuando corresponda.
- Eliminá datos exportados innecesarios y no incrustes imágenes o blobs.
- Revisá el tamaño antes de aplicar; dividí dashboards que crecen demasiado.
- No uses compresión ad hoc salvo que todo el sidecar/provisioning la soporte.

### Flujo GitOps recomendado

- Versionar `dashboard.json`, `app.yaml` y cambios de PromQL en Git.
- Conservar UID de dashboard estables para que enlaces, alerts y referencias no cambien.
- Resolver UID de datasource por entorno o provisionarlo con UID estable.
- Aplicar ConfigMaps con la herramienta declarativa (Kustomize/Helm/Argo CD/Flux).
- Validar JSON en CI y, en staging, hacer polling de `/api/dashboards/uid/...` y de PromQL.
- Revisar diffs: el cambio del dashboard lo produce un commit, no un clic manual en la UI.
- Considerar `editable: false` para evitar desvíos manuales del origen deseado.

---

## 11. Errores comunes

| Problema | Causa probable | Acción |
|---|---|---|
| Dashboard 404 | Falta la label, valor distinto de `"1"` o sidecar aún no sincronizó | Revisar ConfigMap y mantener polling |
| Datasource vacío | UID inventado o inexistente | Descubrir `/api/datasources` y renderizar el UID real |
| Dashboard presente sin datos | Prometheus no scrapea el ServiceMonitor | Revisar selección `release: monitoring`, targets y ventana `[1m]` |
| `NaN` en error rate | Denominador aún sin tasa | Esperar tráfico/muestras; no aprobar un valor no finito |
| Credenciales visibles | `set -x`, `echo`, Secret en YAML o auth en URL/argumentos | Usar variables + stdin, no imprimir y hacer `unset` |
| ConfigMap demasiado grande | JSON exportado con contenido innecesario | Limpiar/dividir y respetar el límite de tamaño |
| Cleanup borró algo ajeno | Selector global por `grafana_dashboard=1` | Borrar sólo `taskflow-obs06-dashboard` por nombre/namespace |

---

## 12. Limpieza

```bash
bash cleanup/11_observabilidad/06_lab_grafana_dashboards_como_codigo.cleanup.sh
```

El cleanup primero borra únicamente `taskflow-obs-dashboards/taskflow-obs06-dashboard`, para
que el sidecar desaprovisione `taskflow-obs06`; luego elimina el namespace propio (app,
ServiceMonitor y helper) y `/tmp/lab-observabilidad-grafana`. Es idempotente, tiene timeouts
y no toca otros ConfigMaps, dashboards ni servicios compartidos.
