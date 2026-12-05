# Solución — `05_lab_gitops_kustomize_applicationset_rollback.sh`

**Script generador:** `scripts/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.sh`
**Escenario creado en:** `/tmp/lab-infra-kustomize`
**Tema:** **Kustomize** (base + overlays), **`ApplicationSet`** (un generador,
N entornos) y **rollback por `git revert`**.

> **Alcance.** Reutiliza ArgoCD (si el lab 04 lo instaló, no lo reinstala).
> Crea los namespaces `taskflow-gitops-dev` y `taskflow-gitops-prod`, un
> `ApplicationSet` y un repo `taskflow/taskflow-gitops-kustomize` en Gitea.
> Cleanup con `GITOPS_CLEANUP_CONFIRM=taskflow-kustomize`.

---

## 1. Por qué Kustomize y no dos charts

Helm parametriza con **templates + values**. Kustomize no tiene templates:
**parchea YAML** con overrides declarativos. Para "el mismo manifiesto en dev y
prod", Kustomize es el idioma nativo de ArgoCD (y `kubectl kustomize` lo hace
sin instalar nada).

```text
repo-src/
├── base/
│   ├── kustomization.yaml     ← los recursos comunes, SIN namespace ni sufijo
│   ├── namespace.yaml
│   ├── configmap.yaml
│   ├── deployment.yaml
│   └── service.yaml
└── overlays/
    ├── dev/kustomization.yaml  ← namespace taskflow-gitops-dev, sufijo -dev
    └── prod/kustomization.yaml ← namespace taskflow-gitops-prod, sufijo -prod, 2 réplicas
```

### La regla de oro: la base no sabe de entornos

```yaml
# base/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
# La base NO fija namespace ni sufijo: eso es responsabilidad de cada overlay.
resources:
  - namespace.yaml
  - configmap.yaml
  - deployment.yaml
  - service.yaml
```

Si la base fijara `namespace:`, cada overlay tendría que **sobreescribirlo** y
el `Namespace` del objeto quedaría en el namespace equivocado. Es el error más
común al empezar con Kustomize.

---

## 2. Overlays: namespace, sufijo y parches

```yaml
# overlays/dev/kustomization.yaml
namespace: taskflow-gitops-dev
nameSuffix: -dev
resources:
  - ../../base
patches:
  - target: {kind: ConfigMap, name: app-config}
    patch: |-
      - op: replace
        path: /data/greeting
        value: "hola desde dev"
```

```yaml
# overlays/prod/kustomization.yaml
namespace: taskflow-gitops-prod
nameSuffix: -prod
resources:
  - ../../base
# Forma moderna de commonLabels (commonLabels está deprecado).
# includeSelectors:false deja los selectores intactos.
labels:
  - pairs:
      entorno: prod
    includeSelectors: false
patches:
  - target: {kind: Deployment, name: app}
    patch: |-
      - op: replace
        path: /spec/replicas
        value: 2
```

### Render real

```bash
kubectl kustomize repo-src/overlays/dev  > /tmp/dev.yaml
kubectl kustomize repo-src/overlays/prod > /tmp/prod.yaml
```

| Objeto | dev | prod |
|---|---|---|
| Namespace | `taskflow-gitops-dev` | `taskflow-gitops-prod` |
| ConfigMap | `app-config-dev` | `app-config-prod` |
| Deployment | `app-dev` (1 réplica) | `app-prod` (**2 réplicas**) |
| Service | `app-dev` | `app-prod` |
| `entorno` label | — | `prod` |
| `greeting` | `hola desde dev` | `hola desde prod` |

> **El `Namespace` también recibe el sufijo.** `nameSuffix` se aplica a todos los
> recursos, incluido el objeto `Namespace`: por eso dev renderiza
> `taskflow-gitops-dev`... pero ojo, el nombre del Namespace es literal en
> `namespace.yaml` (`taskflow-gitops`) + sufijo `-dev` → `taskflow-gitops-dev`.
> Si el nombre del Namespace no coincidiera con el `namespace:` del overlay, el
> `CreateNamespace` fallaría.

### `includeSelectors: false` importa

```yaml
labels:
  - pairs: {entorno: prod}
    includeSelectors: false   # ← esto
```

Con `commonLabels` (o `includeSelectors: true`), Kustomize **agrega la label al
selector** del Deployment. Resultado: el selector cambia, el Deployment es
inmutable en ese campo y **cada sync intenta recrear el ReplicaSet**, con pods
que se reinician sin necesidad. El check del `.answers.sh` lo verifica:

```bash
check "el selector del Deployment es el mismo en ambos entornos" test "$sel_dev" = "$sel_prod"
```

---

## 3. `ApplicationSet`: un generador, N Applications

En vez de escribir una `Application` por entorno (copiar/pegar → drift entre
manifiestos), se declara **una plantilla y un generador**:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: kustomize-envs
  namespace: taskflow-argocd
spec:
  goTemplate: true
  goTemplateOptions: ["missingkey=error"]
  generators:
    - list:
        elements:
          - env: dev
          - env: prod
  template:
    metadata:
      name: 'ks-{{.env}}'
      labels:
        lab: gitops-kustomize
    spec:
      project: default
      source:
        repoURL: http://172.22.0.6:3000/taskflow/taskflow-gitops-kustomize
        targetRevision: main
        path: 'overlays/{{.env}}'
      destination:
        server: https://kubernetes.default.svc
        namespace: 'taskflow-gitops-{{.env}}'
      syncPolicy:
        automated: {prune: true, selfHeal: true}
        syncOptions: [CreateNamespace=true]
```

Resultado:

```text
NAME      SYNC STATUS   HEALTH STATUS
ks-dev    Synced        Healthy
ks-prod   Synced        Healthy
```

### `missingkey=error` no es adorno

```yaml
goTemplateOptions: ["missingkey=error"]
```

Sin él, un typo en la plantilla (`{{.enviroment}}`) se renderiza como
`<no value>` → **nombre vacío / namespace raro**, sin error. Con él, el
`ApplicationSet` falla de forma ruidosa. Es la diferencia entre "no funciona" y
"no funciona y sé por qué".

### Tipos de generador

| Generador | Cuándo |
|---|---|
| `list` | Entornos fijos conocidos (este lab) |
| `git` | Una Application por cada directorio del repo (auto-descubre) |
| `matrix` | Producto cartesiano: entornos × clusters |
| `cluster` | Una por cluster registrado (multi-cluster) |

> **Trampa real que encontramos:** si el `ApplicationSet` define
> `source.kustomize.images`, ese override **gana sobre el overlay**. Nuestro
> primer diseño ponía ahí `nginx:1.25-alpine` y el cambio a `1.27-alpine` del
> overlay **no se aplicaba nunca**. Regla: **la parametrización del Kustomize va
> en el overlay**, el `ApplicationSet` sólo apunta al path.

---

## 4. El ciclo: cambio bueno, cambio roto y rollback

### 4.1 Cambio bueno

```bash
sed -i 's/value: 2/value: 3/' overlays/prod/kustomization.yaml
git commit -am 'prod: 3 replicas' && git push
```

```bash
kubectl get deploy app-prod -n taskflow-gitops-prod -o jsonpath='{.spec.replicas}'
# 3          ← en ~10 s con refresh forzado
```

`ks-dev` sigue con 1 réplica: los entornos están aislados.

### 4.2 Cambio roto

```yaml
images:
  - name: nginx
    newTag: "9.9.9-noexiste"
```

```bash
kubectl get application -n taskflow-argocd ks-prod
# NAME      SYNC STATUS   HEALTH STATUS
# ks-prod   Synced        Progressing

kubectl get pods -n taskflow-gitops-prod
# app-prod-5898977667-v9v2m   0/1   ErrImagePull   0   60s
# app-prod-68df57986-8ck69    1/1   Running        0   65s   ← pods viejos siguen
```

> **`Synced` + `Progressing` no es contradictorio.** El cluster *coincide con
> Git* (por eso Synced: el Deployment ya declara la imagen rota), pero **no está
> sano** (los pods no arrancan). Ésa es justo la señal que querés en un pipeline:
> `sync.status` dice "apliqué lo que pediste"; `health.status` dice "¿funciona?".
> GitOps sin health checks te deja un despliegue roto marcado como exitoso.

Como el rollout de Deployment usa `maxUnavailable`, los pods viejos siguen
sirviendo: **el rollback no es urgente, pero sí necesario** (el despliegue nunca
termina).

### 4.3 Rollback: `git revert`

No hay `argocd app rollback` en el flujo normal: se revierte en Git.

```bash
git revert --no-edit HEAD
git push
```

```text
29cbb06 Revert "prod: tag roto"
1dcc7bc prod: tag roto
23e98c8 prod: 3 replicas
```

```bash
kubectl get application -n taskflow-argocd ks-prod
# ks-prod   Synced   Healthy            ← en ~10 s
kubectl get deploy app-prod -n taskflow-gitops-prod \
  -o jsonpath='{.spec.replicas} {.spec.template.spec.containers[0].image}'
# 3 nginx:1.25-alpine
```

Fijate en lo que **no** volvió: las 3 réplicas del commit bueno **se conservan**
porque el revert deshace *sólo* el commit roto. Ésa es la ventaja de revertir
sobre "volver a la versión anterior": no perdés los cambios intermedios buenos.

> **Rollback vs redeploy.** `git revert` crea un commit nuevo (historial
> auditable, nadie reescribe el pasado). `git reset --hard` + `push -f` borra
> historia: en un repo compartido es un incidente, no un rollback.

---

## 5. Re-ejecutabilidad

El `.answers.sh` **resetea el repo al estado base** dos veces: al empezar y al
terminar (`reset_repo_to_base`). Sin eso, la segunda corrida arrancaría con
`prod: 3 replicas` + `9.9.9-noexiste` y todos los checks de "estado inicial"
fallarían.

```bash
reset_repo_to_base() {
  dir="$(mktemp -d ...)"          # clon temporal FUERA del escenario
  git clone ... "$dir"
  find "$dir" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf -- {} +
  cp -a repo-src/. "$dir/"        # repo-src es la fuente de verdad
  git add -A && git commit && git push --force
}
```

`--force` es aceptable acá porque el repo es **exclusivo del lab** y su
contenido canónico es `repo-src/`. En un repo compartido nunca.

---

## 6. Validación con las respuestas

```bash
bash scripts/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.sh
bash soluciones/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.answers.sh
```

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, helm/kubectl/git/curl/docker, cluster, entorno de Gitea |
| 1 | Base sin namespace/sufijo; overlays con namespace, sufijo, réplicas y patches; render de ambos; **selector idéntico** |
| 2 | ArgoCD instalado, CRD de ApplicationSet, `AppProject default`, controller Ready, credencial del repo, IP interna alcanzable |
| 3 | `ApplicationSet` aplicado; generador produce **exactamente 2** Applications etiquetadas; cada una con su path |
| 4 | Ambas en Synced/Healthy; namespaces; réplicas 1 y 2; saludos correctos; **aislamiento cruzado** |
| 5 | Cambio en Git → prod 3 réplicas; **dev no se afecta** |
| 6 | Imagen rota → cluster la toma, deja de estar Healthy, pods `ErrImagePull` |
| 7 | `git revert` → Synced/Healthy con la imagen buena y las 3 réplicas; repo restaurado |
| 8 | Monitoring intacto, Gitea responde, sin token en claro, sin clones versionados |

`GITOPS_SKIP_GIT_PUSH=1` saltea los pasos que escriben en Git.

Corridas verificadas: 2 completas consecutivas + ciclo frío + tras cleanup.

---

## 7. Limpieza

```bash
bash cleanup/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.cleanup.sh  # lista
GITOPS_CLEANUP_CONFIRM=taskflow-kustomize \
  bash cleanup/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.cleanup.sh
```

Orden: `ApplicationSet` → Applications con cascade → namespaces → Secret →
repo de Gitea → directorio local.

> **El `ApplicationSet` primero.** Si borrás las Applications antes, el
> controller del `ApplicationSet` **las vuelve a crear** en el siguiente ciclo
> (es su trabajo). Primero se quita el generador, después sus productos.

**ArgoCD no se desinstala**: lo comparte el lab 04. Si este lab lo instaló, el
cleanup lo dice al final con el comando exacto.

---

## 8. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| Las Applications se recrean al borrarlas | El `ApplicationSet` sigue vivo | Borrar primero el `ApplicationSet` |
| Los pods se recrean en cada sync | `commonLabels`/`includeSelectors:true` cambió el selector | `labels: [{pairs: ..., includeSelectors: false}]` |
| El cambio del overlay no se aplica | `source.kustomize.images` en el `ApplicationSet` pisa el overlay | Quitar el override y dejarlo en el overlay |
| Nombre de Application con `<no value>` | Template sin `missingkey=error` | Agregar `goTemplateOptions: ["missingkey=error"]` |
| `CreateNamespace` falla / namespace raro | El `Namespace` renderizado no coincide con `destination.namespace` | Revisar `nameSuffix` sobre el objeto `Namespace` |
| `Synced` pero el deploy está roto | Falta mirar `health.status` | Usar health checks en el pipeline |
| Rollback "no funciona" | Se hizo `reset` en vez de `revert` | `git revert` + push |
| `kustomize` tira warning de deprecación | `commonLabels` | Migrar a `labels: [{pairs: ...}]` |
| Un entorno ve los recursos del otro | `namespace:` faltante en el overlay | Declararlo en cada overlay |
