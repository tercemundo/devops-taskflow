# Solución — `05_lab_helm_gitops.sh`

**Script generador:** `scripts/10_app_integrador/05_lab_helm_gitops.sh`
**Escenario creado en:** `/tmp/lab-app-helm-gitops`
**Tema:** empaquetar el stack en un **chart Helm** con overlays por entorno y
entregarlo por **GitOps** con ArgoCD: el estado deseado vive en Git y un
controlador lo reconcilia con el clúster.

> **Alcance.** El generador crea el chart, `values-prod.yaml`, la Application de
> ArgoCD y los manifiestos renderizados. La `answers.sh` instala el release con
> Helm y, con `GITOPS_LIVE=1`, publica en Gitea, sincroniza ArgoCD y demuestra
> drift + self-heal. Cleanup con `APP_CLEANUP_CONFIRM=/tmp/lab-app-helm-gitops`.

---

## 1. Del manifiesto suelto al chart

En el lab 03 había YAML planos. Si mañana hay que desplegar lo mismo en
"producción" con más réplicas, se copian los archivos y se editan a mano: dos
fuentes de verdad que se desincronizan.

Un chart separa **plantilla** (cómo) de **valores** (cuánto):

```text
chart/taskflow/
├── Chart.yaml            nombre, versión, appVersion
├── values.yaml           valores por defecto (dev)
├── values-prod.yaml      sólo lo que cambia en prod
└── templates/
    ├── _helpers.tpl      nombres y labels reutilizables
    ├── configmap.yaml
    ├── mariadb.yaml      Service headless + StatefulSet
    ├── backend.yaml      Service + Deployment
    ├── audit.yaml        Service + Deployment
    ├── frontend.yaml     Service + Deployment
    └── ingress.yaml      condicionado a .Values.ingress.enabled
```

```bash
helm template t chart/taskflow | grep -c '^kind:'     # 10 objetos
helm template t chart/taskflow -f chart/taskflow/values-prod.yaml | grep replicas
```

| Dev (`values.yaml`) | Prod (`values-prod.yaml`) |
|---|---|
| backend `replicas: 2` | backend `replicas: 3` |
| audit `replicas: 1` | audit `replicas: 2` |
| MariaDB `storage: 1Gi` | MariaDB `storage: 5Gi` |

> **Una plantilla, dos entornos.** La `answers.sh` verifica que prod sube a 3
> réplicas y 5Gi **sin** que cambie ninguna plantilla. Es la prueba de que el
> overlay funciona: sólo se sobreescriben valores.

---

## 2. El error de diseño: el chart no declara su propio Namespace

Primer intento de `helm upgrade --install`:

```text
Error: unable to continue with install: Namespace "taskflow-app" ... exists and
cannot be imported into the current release: invalid ownership metadata ...
```

Y si el chart **sí** declara el `Namespace`, Helm intenta poseer el namespace
donde él mismo se instala: un recurso no puede ser dueño de su propio contenedor.

La solución es dejar que `helm install -n <ns> --create-namespace` lo cree:

```bash
helm upgrade --install taskflow chart/taskflow \
  -n taskflow-app --create-namespace
```

> **Por qué.** Helm anota cada objeto con `meta.helm.sh/release-name` para saber
> qué gestiona. El namespace es el **contenedor** del release, no un objeto más
> del release. Por eso la plantilla `namespace.yaml` del chart queda vacía a
> propósito, con un comentario que lo explica.

---

## 3. Migrar recursos vivos a Helm (el problema real)

El lab 03 dejó los objetos creados con `kubectl apply`. Al instalar el chart,
Helm se niega a "adoptar" objetos que no llevan sus etiquetas:

```text
invalid ownership metadata; label validation error:
missing key "app.kubernetes.io/managed-by": must be set to "Helm"
```

Y al etiquetarlos, aparece el segundo muro: **conflicto de field management** de
server-side apply, porque `kubectl set image` ya era dueño del campo `image`.

```text
conflict with "kubectl-set" using apps/v1:
.spec.template.spec.containers[name="backend-api"].image
```

La forma limpia y **no destructiva** (no borra el PVC de MariaDB ni corta el
servicio) es ceder la propiedad explícitamente. Helm 4 lo resuelve con dos flags:

```bash
helm upgrade --install taskflow chart/taskflow -n taskflow-app \
  --take-ownership \      # ignora la falta de anotaciones de Helm y adopta
  --force-conflicts \     # resuelve el conflicto de SSA a favor del chart
  --set image.tag=<SHA>
```

| Alternativa | Por qué no |
|---|---|
| `kubectl delete` y recrear | Pierde el PVC de MariaDB y hay downtime |
| Editar anotaciones a mano en cada objeto | Funciona, pero no resuelve el conflicto SSA |
| `--take-ownership --force-conflicts` | Adopta sin recrear y resuelve el conflicto |

> **Lo didáctico.** Este lab reproduce el problema que aparece *siempre* al
> "helmificar" un sistema que ya corría con manifiestos. Saber que existe
> `--take-ownership` evita el reflejo destructivo de borrar y recrear.

---

## 4. El tag de la imagen debe existir en el registry

`helm template` fija la imagen por tag. Si el tag del commit (`aa5dc97`) no está
publicado, el pod queda en `ImagePullBackOff`:

```text
Failed to pull image ".../taskflow-web:aa5dc97": not found
```

En un flujo real lo garantiza el CI (lab 01). En el lab, la `answers.sh` verifica
y, si falta, construye y publica el tag antes de instalar:

```bash
curl -s http://127.0.0.1:5000/v2/taskflow-web/tags/list | grep -q "\"$TAG\""
```

Además, un pod que ya cayó en `ImagePullBackOff` arrastra un backoff exponencial
que puede superar el `--wait` de Helm **aunque la imagen ya esté**. Por eso:

- no se usa `--wait` de Helm: se espera con `kubectl rollout status` (diagnóstico
  claro, recurso por recurso);
- se borran los pods atascados en `ImagePullBackOff` para reiniciar el backoff.

> **`--wait` vs `rollout status`.** `--wait` devuelve un `timed out` opaco.
> `rollout status` por deployment dice **cuál** no llegó y permite mostrar sus
> eventos. Para depurar, el segundo es infinitamente mejor.

---

## 5. Helm: revisión, rollback y propiedad

```bash
helm history taskflow -n taskflow-app          # revisiones
helm rollback taskflow 7 -n taskflow-app       # volver a la 7
helm status taskflow -n taskflow-app           # deployed
```

Cada `upgrade` crea una **revisión** inmutable: el historial es el "git log" del
despliegue. `rollback` reaplica una revisión anterior sin reconstruir nada.

> **Por qué importa.** Un `helm rollback` de segundos es la diferencia entre un
> incidente de 2 minutos y uno de 40. La `answers.sh` crea una revisión nueva,
> hace rollback y verifica que la revisión anterior quedó activa.

---

## 6. GitOps: el estado deseado vive en Git

Con Helm, *alguien* ejecuta `helm upgrade`. Con GitOps, **nadie** lo ejecuta: se
hace un commit y un controlador (ArgoCD) reconcilia el clúster.

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
spec:
  source:
    repoURL: http://<gitea-ip>:3000/taskflow/taskflow-gitops-10
    path: manifests
  destination:
    namespace: taskflow-gitops
  syncPolicy:
    automated:
      prune: true      # borra lo que ya no está en Git
      selfHeal: true   # revierte cambios hechos a mano en el clúster
```

| Modo | Quién aplica | Fuente de verdad |
|---|---|---|
| Imperativo | Una persona con `kubectl` | La memoria de esa persona |
| Helm (push) | El CI ejecuta `helm upgrade` | El chart + values |
| **GitOps (pull)** | ArgoCD vigila Git | **Git** |

### Tres detalles que rompen el live

**1. La URL del repo debe ser interna.** ArgoCD corre **dentro** del clúster;
Gitea es un contenedor en el host. `localhost:3000` o `gitea:3000` **no**
resuelven desde un pod. Hay que conectar Gitea a la red del clúster y usar su IP:

```bash
docker network connect k3d-tf-lab taskflow-gitea-server
GITEA_IP=$(docker inspect taskflow-gitea-server \
  --format '{{(index .NetworkSettings.Networks "k3d-tf-lab").IPAddress}}')
# repoURL: http://172.22.0.6:3000/taskflow/taskflow-gitops-10
```

**2. Dos gestores sobre los mismos objetos se pelean.** El release de Helm vive
en `taskflow-app`; si ArgoCD aplicara los mismos objetos ahí, ambos se pisarían.
Por eso el GitOps despliega en un namespace **distinto** (`taskflow-gitops`):

```bash
helm template taskflow chart/taskflow \
  --namespace taskflow-gitops --set namespace=taskflow-gitops \
  --set ingress.enabled=false
```

> El Ingress se desactiva en el namespace de GitOps porque ya existe uno con el
> host `taskflow.local` en `taskflow-app`, y Traefik no admite rutas duplicadas.

**3. El Secret no viaja en Git.** El chart referencia `db-credentials`; la
`answers.sh` lo crea en `taskflow-gitops` antes del sync (en producción lo haría
External Secrets, módulo 09).

---

## 7. Drift y self-heal: la prueba de que Git manda

```bash
kubectl -n taskflow-gitops scale deployment audit-worker --replicas=3
# alguien "arregló" algo a mano...
```

Con `selfHeal: true`, ArgoCD detecta que el clúster difiere de Git y lo revierte:

```text
drift inyectado: audit-worker replicas 1 -> 3
OK: selfHeal revirtió el cambio manual (replicas=1)
```

| Estado de la Application | Significado |
|---|---|
| `Synced` | El clúster coincide con Git |
| `OutOfSync` | Hay diferencias (drift o cambio pendiente de sync) |
| `Progressing` | Aplicando cambios |
| `Healthy` | Los workloads están sanos |

> **Sin `selfHeal`, el drift gana.** Un cambio manual sobrevive hasta el próximo
> sync. Con `selfHeal`, cualquier desvío se corrige solo: el clúster vuelve a ser
> lo que dice Git. Es lo que hace auditable un despliegue.

---

## 8. Verificaciones del `answers.sh`

| # | Verificación |
|---|---|
| 1 | Escenario y marca de propiedad |
| 2 | `helm lint` sin errores |
| 3 | Renderiza ConfigMap, Service, StatefulSet, Deployment, Ingress |
| 4 | El chart **no** declara su propio Namespace |
| 5 | `values-prod.yaml` sube backend a 3 réplicas y PVC a 5Gi |
| 6 | Las imágenes del tag existen en el registry (se publican si faltan) |
| 7 | `helm upgrade --install` con `--take-ownership --force-conflicts` |
| 8 | Todo `Ready` (rollout status por recurso) |
| 9 | Los recursos son `managed-by Helm` y `helm status: deployed` |
| 10 | `helm rollback` vuelve a la revisión anterior |

Con `GITOPS_LIVE=1`:

| # | Verificación |
|---|---|
| 11 | Gitea alcanzable desde el clúster por su IP interna |
| 12 | Manifiestos publicados en `taskflow/taskflow-gitops-10` |
| 13 | Secret de repo registrado en ArgoCD |
| 14 | Application `Synced/Healthy` |
| 15 | Stack de `taskflow-gitops` Ready (gestionado por ArgoCD) |
| 16 | **Drift** inyectado y **selfHeal** lo revierte |

```text
RESULTADO: todas las verificaciones OK
```

---

## 9. Limpieza

```bash
# sólo lista
bash cleanup/10_app_integrador/05_lab_helm_gitops.cleanup.sh

# borra Application + namespace GitOps + Secret + escenario
APP_CLEANUP_CONFIRM=/tmp/lab-app-helm-gitops \
  bash cleanup/10_app_integrador/05_lab_helm_gitops.cleanup.sh

# además desinstala el release Helm de taskflow-app
APP_CLEANUP_CONFIRM=/tmp/lab-app-helm-gitops APP_CLEANUP_HELM=1 \
  bash cleanup/10_app_integrador/05_lab_helm_gitops.cleanup.sh
```

- Borra la Application **antes** del namespace: su finalizer elimina los recursos
  gestionados; si se borra el namespace primero, la Application queda huérfana.
- El release Helm de `taskflow-app` se conserva por defecto (es el stack del lab
  03 "helmificado").
- No toca monitoring, Gitea, el operador ArgoCD, ESO ni otros namespaces.

---

## 10. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `invalid ownership metadata` | Objetos creados fuera de Helm | `--take-ownership` |
| `conflict with "kubectl-set"` | Field manager de SSA previo | `--force-conflicts` |
| `Namespace ... cannot be imported` | El chart declara su propio ns | Quitarlo; usar `--create-namespace` |
| `ImagePullBackOff` con el tag del commit | El tag no está en el registry | Publicarlo (o dejar que el answers lo haga) |
| `--wait` da `timed out` sin detalle | Backoff de pods rotos | `rollout status` + borrar pods atascados |
| ArgoCD `ComparisonError` | URL del repo no alcanzable desde el pod | IP interna de Gitea + red del clúster |
| Application `OutOfSync` eterna | Drift que no se aplica | Revisar `status.conditions` de la Application |
| El drift no se revierte | `selfHeal: false` | Activarlo en `syncPolicy.automated` |
| Helm y ArgoCD se pelean | Ambos gestionan los mismos objetos | Namespaces separados |

---

## 11. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| Chart local | Chart versionado en un registry OCI (`helm push`) |
| `values-prod.yaml` en el repo | Valores por entorno desde un gestor de config |
| Secret creado a mano | External Secrets / Sealed Secrets (módulo 09) |
| `selfHeal` en un solo clúster | ArgoCD con App-of-Apps + ApplicationSets multi-clúster |
| Sync automático sin gates | Sync waves, hooks y aprobación manual en prod |
| Sin pruebas post-deploy | `helm test` / smoke tests en el pipeline |
| Rollback manual | Rollback automático ante fallo de health (Argo Rollouts) |
| Sin política de retención | `revisionHistoryLimit` y retención de imágenes |
