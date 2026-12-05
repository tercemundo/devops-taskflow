# Solución — `01_lab_helm_chart_lint_template_install_rollback.sh`

**Script generador:** `scripts/08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.sh`
**Escenario creado en:** `/tmp/lab-infra-helm`
**Tema:** chart de Helm propio, `helm lint`, `helm template`, `helm install`,
`helm upgrade` con `values-prod.yaml` y `helm rollback`.

> **Alcance.** El generador **no toca el cluster**: sólo escribe el chart en
> `/tmp/lab-infra-helm`. El ejercicio instala un release real en el namespace
> `taskflow-helm` (el único que se crea) y el cleanup lo elimina con
> `HELM_CLEANUP_CONFIRM=taskflow-helm`.

---

## 1. Estructura del chart

```text
chart/
├── Chart.yaml                      # apiVersion: v2, name, version, appVersion
├── values.yaml                     # valores por defecto
├── templates/
│   ├── _helpers.tpl                # name / fullname / labels / selectorLabels
│   ├── configmap.yaml
│   ├── deployment.yaml
│   ├── service.yaml
│   └── NOTES.txt
└── values-prod.yaml                # overrides para el upgrade
```

`Chart.yaml`:

```yaml
apiVersion: v2
name: taskflow-app
type: application
version: 0.1.0          # versión del CHART
appVersion: "1.0.0"     # versión de la APP (distinta cosa)
```

> **`version` ≠ `appVersion`.** `version` versiona el paquete (lo que cambia
> cuando tocás las plantillas); `appVersion` describe la aplicación desplegada.
> Confundirlos es el error clásico: cambiás el tag de la imagen y no subís
> `version`, y Helm cree que el chart es el mismo.

---

## 2. Los helpers y por qué el selector es estable

`templates/_helpers.tpl`:

```gotemplate
{{- define "taskflow-app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "taskflow-app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
```

| Label | ¿Va en el selector? | Por qué |
|---|---|---|
| `app.kubernetes.io/name` | ✅ | Identifica la app: estable |
| `app.kubernetes.io/instance` | ✅ | Distingue releases del mismo chart |
| `app.kubernetes.io/version` | ❌ | **Inmutable**: cambiarlo rompe el upgrade |
| `helm.sh/chart` | ❌ | Cambia con cada versión del chart |

El selector de un `Deployment` es **inmutable** después de crearlo. Si metés la
versión en el selector, el `helm upgrade` falla con:

```text
Error: UPGRADE FAILED: cannot patch "..." with kind Deployment:
field is immutable
```

Por eso `labels` (completo) va en `metadata.labels` y `selectorLabels` (mínimo)
va en el selector y en las labels del pod.

---

## 3. Lint y render: sin tocar el cluster

```bash
cd /tmp/lab-infra-helm
helm lint chart/
```

```text
==> Linting chart/
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
```

`[INFO]` no es error. `helm lint` verifica: YAML válido, `Chart.yaml` completo,
plantillas que renderizan, values coherentes, y buenas prácticas.

```bash
# Render completo (lo que se aplicaría), sin instalar nada
helm template demo chart/ --namespace taskflow-helm

# Precedencia de valores: --set gana sobre values.yaml
helm template demo chart/ --namespace taskflow-helm --set replicaCount=3 \
  | grep -A1 'replicas:'
#   replicas: 3

# Un archivo de values gana sobre values.yaml y pierde contra --set
helm template demo chart/ --namespace taskflow-helm -f values-prod.yaml \
  | grep -E 'image:|FEATURE_FLAG'
#   image: "nginx:1.27-alpine"
#   FEATURE_FLAG: "true"
```

**Precedencia (menor → mayor):** `values.yaml` → `-f` (el último gana) → `--set`.

> `helm template` es el `terraform plan` de Helm: te muestra el manifiesto final
> sin crear nada. Usalo siempre antes de instalar en un cluster real.

---

## 4. El checksum del ConfigMap: rollouts por cambio de configuración

```yaml
annotations:
  checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}
```

El `Deployment` no se reinicia solo cuando cambia el `ConfigMap`. Metiendo el
hash del ConfigMap en una annotation del pod template, cualquier cambio de
configuración altera el hash ⇒ cambia el pod template ⇒ **nuevo rollout**.
Es el patrón estándar para que `helm upgrade` aplique cambios de config.

---

## 5. Install, upgrade y rollback

```bash
helm install demo chart/ --namespace taskflow-helm --create-namespace
```

```text
STATUS: deployed
REVISION: 1
```

```bash
helm upgrade demo chart/ -n taskflow-helm -f values-prod.yaml
helm history demo -n taskflow-helm
```

```text
REVISION  STATUS      CHART                DESCRIPTION
1         superseded  taskflow-app-0.1.0   Install complete
2         deployed    taskflow-app-0.1.0   Upgrade complete
```

Efecto del upgrade (valores reales):

| Campo | Revisión 1 | Revisión 2 |
|---|---|---|
| réplicas | 1 | **2** |
| imagen | `nginx:1.25-alpine` | **`nginx:1.27-alpine`** |
| `LOG_LEVEL` | `info` | **`warn`** |
| `FEATURE_FLAG` | `false` | **`true`** |

```bash
helm rollback demo 1 -n taskflow-helm
```

```text
Rollback was a success! Happy Helming!
```

```text
REVISION  STATUS      DESCRIPTION
1         superseded  Install complete
2         superseded  Upgrade complete
3         deployed    Rollback to 1
```

Todo vuelve: **1 réplica**, `nginx:1.25-alpine`, `FEATURE_FLAG=false`.

> **Rollback no borra la revisión mala.** Crea una **revisión nueva** (3) con el
> contenido de la 1. El historial es append-only: por eso podés volver a subir
> con otro `rollback` a la 2.

### Historias y rollback

```bash
helm history demo -n taskflow-helm          # todas las revisiones
helm get values demo -n taskflow-helm       # values de la revisión actual
helm get values demo -n taskflow-helm -r 1  # values de una revisión vieja
helm rollback demo 0 -n taskflow-helm       # 0 = revisión anterior
```

---

## 6. Validación con las respuestas

```bash
bash scripts/08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.sh
REQUIRE_HELM=1 \
  bash soluciones/08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.answers.sh
```

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, helm, kubectl y cluster accesible |
| 1 | `Chart.yaml`, `values.yaml`, helpers, selector sin versión, checksum del ConfigMap, `targetPort` |
| 2 | `lint` 0 failed; render con Deployment/Service/ConfigMap; precedencia de `--set` y `-f` |
| 3 | Install en `taskflow-helm`, revisión 1, pod `Running` |
| 4 | Upgrade a revisión 2: 2 réplicas, `1.27-alpine`, `FEATURE_FLAG=true` |
| 5 | Rollback: 3 revisiones, vuelve a 1 réplica, `1.25-alpine`, `FEATURE_FLAG=false` |
| 6 | Release sólo en `taskflow-helm`, monitoring intacto, sin secretos en el chart |

Es **re-ejecutable**: si el release existe, lo desinstala y reinstala.

---

## 7. Limpieza

```bash
bash cleanup/08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.cleanup.sh
```

- **Sin token:** desinstala el release `demo` y **preserva** el namespace
  `taskflow-helm` (te avisa cómo borrarlo).
- **Con `HELM_CLEANUP_CONFIRM=taskflow-helm`:** además borra el namespace y el
  directorio del lab.
- Idempotente; **no toca** `monitoring`, `kube-system`, Gitea ni otros
  namespaces o releases.

Ciclo probado: cleanup sin token → con token → tercera corrida idempotente →
respuestas recrean todo.

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `field is immutable` en el selector | Pusiste la versión en `selectorLabels` | Dejá sólo `name` + `instance` |
| `Error: INSTALLATION FAILED: cannot re-use a name` | El release ya existe | `helm uninstall` o `helm upgrade --install` |
| `rendered manifests contain a resource that already exists` | El release quedó a medias | `helm uninstall -n <ns>` y reinstalar |
| Los pods no se reinician al cambiar config | Falta el checksum | Usá `checksum/config` como en el chart |
| `values-prod.yaml` no aplica | Olvidaste `-f` | `helm upgrade ... -f values-prod.yaml` |
| `--set` no pisa el archivo | Orden de precedencia | `--set` va último; es el de mayor prioridad |
| `helm lint` marca `icon is recommended` | Sólo informativo | Ignorar `[INFO]` |
