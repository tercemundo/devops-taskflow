# Solución — `04_lab_gitops_argocd_sync_drift_selfheal.sh`

**Script generador:** `scripts/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.sh`
**Escenario creado en:** `/tmp/lab-infra-gitops`
**Tema:** **GitOps con ArgoCD**: instalación, `Application` declarativa, auto-sync,
**drift → self-heal**, **prune** y **commit en Git → cluster**.

> **Alcance.** Crea los namespaces `taskflow-argocd` y `taskflow-gitops-app`, y un
> repo `taskflow/taskflow-gitops-lab` en el Gitea local. Nada más.
> Cleanup con `GITOPS_CLEANUP_CONFIRM=taskflow-gitops`.

---

## 1. Qué es GitOps (en una frase)

> El **estado deseado vive en Git**. Un agente dentro del cluster (ArgoCD) lo lee,
> lo compara con el estado real y **converge**: crea lo que falta, corrige lo que
> cambió a mano y borra lo que ya no está declarado.

La consecuencia práctica: **nadie hace `kubectl apply` en producción**. Se hace
un commit. Y "rollback" pasa a ser `git revert`, no un comando especial.

```text
Git (manifiestos)  ──pull──▶  ArgoCD  ──compare──▶  Cluster
        ▲                        │                     │
        │                        └──────sync──────────▶│
        └───────── commit ────────────────◀── drift ───┘
```

---

## 2. Instalación: por qué sin `server`

El generador instala ArgoCD con Helm **sin el componente `server`** (la UI/API):

```bash
helm upgrade --install argocd argo/argo-cd -n taskflow-argocd --create-namespace \
  --set server.enabled=false \
  --set applicationSet.enabled=false \
  --set notifications.enabled=false \
  --set dex.enabled=false \
  --set redis.exporter.enabled=false \
  --set "configs.params.timeout\.reconciliation=30s"
```

| Componente | ¿Hace falta en el lab? | Por qué |
|---|---|---|
| `application-controller` | **Sí** | Es el cerebro: reconcilia y hace el sync |
| `repo-server` | **Sí** | Clona Git y renderiza los manifiestos |
| `redis` | **Sí** | Caché del repo-server |
| `server` (UI/API) | No | Todo se verifica con `kubectl` sobre los CRDs |
| `dex` | No | Sólo para login OIDC; el lab no tiene usuarios |
| `notifications` | No | Sólo manda avisos |
| `applicationSet` | No | Se agrega en el lab 05 |

> **Trampa real que encontramos:** al deshabilitar el `server`, **no se crea el
> `AppProject` `default`** (lo crea el server al arrancar). Sin él, cada
> `Application` queda con `InvalidSpecError: Application referencing project
> default which does not exist` y **no sincroniza nada**. Hay que crearlo a mano:

```bash
kubectl apply -f - <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: default
  namespace: taskflow-argocd
spec:
  sourceRepos: ["*"]
  destinations: [{namespace: "*", server: "*"}]
  clusterResourceWhitelist: [{group: "*", kind: "*"}]
EOF
```

**Síntoma típico:** `sync=Unknown health=Unknown` para siempre, con el evento
`Application referencing project default which does not exist`.

---

## 3. Conectividad cluster → Gitea (el problema de red)

ArgoCD corre **dentro** del cluster; Gitea escucha en el host en
`127.0.0.1:3000`. Desde un pod, `127.0.0.1` es el propio pod, y
`host.k3d.internal` no resuelve en este setup.

Solución del lab: conectar el contenedor de Gitea a la red del cluster k3d.

```bash
docker network connect k3d-tf-lab taskflow-gitea-server
docker inspect taskflow-gitea-server \
  --format '{{(index .NetworkSettings.Networks "k3d-tf-lab").IPAddress}}'
# 172.22.0.6
```

Ahora el repo es accesible desde los pods en `http://172.22.0.6:3000/...`.
El generador hace esto de forma **idempotente** (sólo si el contenedor no está
ya en la red) y el cleanup lo deja como está.

> **La IP puede cambiar** si se recrea el contenedor. El generador la **lee** en
> cada corrida, no la hardcodea.

### Credenciales del repo

Nunca en la URL (`http://user:token@...` queda en logs, en `.git/config`, en
`ps`). Se usa un Secret tipado de ArgoCD:

```bash
kubectl -n taskflow-argocd create secret generic gitops-repo-creds \
  --from-literal=type=git \
  --from-literal=url="http://172.22.0.6:3000/taskflow/taskflow-gitops-lab" \
  --from-literal=username=taskflow \
  --from-literal=password="$GITEA_TOKEN" \
  --dry-run=client -o yaml \
| kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
| kubectl apply -f -
```

La label `argocd.argoproj.io/secret-type=repository` es la que hace que ArgoCD
lo trate como credencial de repo. Sin ella, el Secret es invisible para ArgoCD.

---

## 4. La `Application`: el contrato

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: taskflow-gitops-demo
  namespace: taskflow-argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io   # borra sus recursos al borrarse
spec:
  project: default
  source:
    repoURL: http://172.22.0.6:3000/taskflow/taskflow-gitops-lab
    targetRevision: main
    path: manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: taskflow-gitops-app
  syncPolicy:
    automated:
      prune: true       # borra lo que ya no está en Git
      selfHeal: true    # revierte cambios manuales
    syncOptions:
      - CreateNamespace=true
      - PruneLast=true
    retry:
      limit: 5
      backoff: {duration: 5s, factor: 2, maxDuration: 1m}
```

| Campo | Qué hace | Si falta |
|---|---|---|
| `targetRevision: main` | Rama a seguir | Queda fijo en la revisión inicial |
| `prune: true` | Borra recursos huérfanos | Quedan recursos "zombi" cobrando |
| `selfHeal: true` | Revierte drift | El cluster se desvía para siempre |
| `CreateNamespace=true` | Crea el namespace destino | Falla si no existe |
| `finalizers` | Limpia al borrar la app | Quedan recursos huérfanos |
| `retry` | Reintenta syncs fallidos | Un fallo transitorio deja OutOfSync |

Con `prune: false` (default) borrar un manifiesto **no** borra el recurso del
cluster: ArgoCD lo deja de gestionar y queda vivo. Es la causa #1 de basura en
clusters con GitOps mal configurado.

---

## 5. El ciclo GitOps, observado

### 5.1 Sync inicial

```bash
kubectl apply -f application.yaml
kubectl get application -n taskflow-argocd taskflow-gitops-demo \
  -o jsonpath='{.status.sync.status} {.status.health.status}{"\n"}'
# Synced Healthy   (en ~20s con reconciliation=30s)
```

ArgoCD crea el namespace, el ConfigMap, el Deployment y el Service.

> **Truco para no esperar el ciclo periódico:** forzar una reconciliación.
> ```bash
> kubectl annotate application -n taskflow-argocd taskflow-gitops-demo \
>   argocd.argoproj.io/refresh=normal --overwrite
> ```

### 5.2 Cómo saber que un recurso lo gestiona ArgoCD

ArgoCD marca cada recurso con una **annotation de tracking** (no labels):

```bash
kubectl get cm gitops-app-config -n taskflow-gitops-app \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id}'
# taskflow-gitops-demo:/ConfigMap:taskflow-gitops-app/gitops-app-config
```

Formato: `<app>:<group>/<kind>:<namespace>/<name>`.

### 5.3 Drift → self-heal

```bash
# Cambio "a mano" en el cluster (lo que GitOps prohíbe)
kubectl patch cm gitops-app-config -n taskflow-gitops-app --type merge \
  -p '{"data":{"version":"99-manual"}}'
kubectl get cm gitops-app-config -n taskflow-gitops-app -o jsonpath='{.data.version}'
# 99-manual

sleep 30
kubectl get cm gitops-app-config -n taskflow-gitops-app -o jsonpath='{.data.version}'
# 1          ← revertido por selfHeal
```

Resultado medido: **~20 s** hasta que el valor volvió a `1`.

> **Lección:** con `selfHeal: true`, `kubectl edit` es inútil: dura lo que tarda
> la reconciliación. Para cambiar algo de verdad, **commit en Git**.

### 5.4 Prune: borrar a mano tampoco sirve

```bash
kubectl delete cm gitops-app-config -n taskflow-gitops-app
# ArgoCD lo recrea en el siguiente ciclo
kubectl get cm gitops-app-config -n taskflow-gitops-app -o name
# configmap/gitops-app-config
```

### 5.5 El cambio legítimo: commit en Git

```bash
git clone http://localhost:3000/taskflow/taskflow-gitops-lab.git /tmp/repo
cd /tmp/repo
sed -i 's/version: "1"/version: "2"/' manifests/configmap.yaml
git -c user.name=lab -c user.email=lab@local commit -qam 'version 2'
git push origin main
```

```bash
# esperar convergencia
kubectl get cm gitops-app-config -n taskflow-gitops-app -o jsonpath='{.data.version}'
# 2
kubectl get application -n taskflow-argocd taskflow-gitops-demo \
  -o jsonpath='sync={.status.sync.status} health={.status.health.status} rev={.status.sync.revision}{"\n"}'
# sync=Synced health=Healthy rev=6d6ec455...
```

Latencia observada: **~3 min** con `timeout.reconciliation=30s` y polling de
`5s` en el script de verificación (dominado por el webhook, que aquí no existe:
en un repo real el push dispara el refresh en segundos).

> **Sin webhook no hay sync instantáneo.** ArgoCD sondea cada
> `timeout.reconciliation`. En producción se configura un webhook de Gitea
> (`/api/webhook`) para que el push dispare el refresh.

---

## 6. Re-ejecutabilidad (detalle de diseño del `.answers.sh`)

Un test que cambia `version` en Git **no es idempotente**: la segunda corrida
encuentra `version: 5844` y falla el check "la versión desplegada es la de Git
(1)". La solución del `.answers.sh` es una función que **resetea el estado
deseado a 1** al empezar (si hace falta) y **al terminar**:

```bash
set_desired_version() {   # clona, edita el ConfigMap, commit, push, espera convergencia
  ...
}
```

Así el lab se puede correr las veces que quieras y siempre parte del mismo
estado. **Regla:** todo test que escribe en Git debe restaurar el estado inicial.

---

## 7. Validación con las respuestas

```bash
bash scripts/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.sh
bash soluciones/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.answers.sh
```

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, helm/kubectl/git/curl, cluster, entorno de Gitea |
| 1 | ArgoCD instalado, CRDs, controller y repo-server Ready, `AppProject default` |
| 2 | Gitea en la red del cluster, Secret de repo tipado, token no está en claro |
| 3 | `Application` con automated/prune/selfHeal/CreateNamespace/retry/finalizer; llega a Synced/Healthy |
| 4 | Namespace, ConfigMap, Deployment creados; `tracking-id` de ArgoCD; pod Ready |
| 5 | Drift aplicado (`99-manual`) y **revertido** por self-heal |
| 6 | ConfigMap borrado a mano **recreado** |
| 7 | Commit en Git aplicado al cluster; vuelta a Synced/Healthy; estado restaurado |
| 8 | Monitoring intacto (3 releases), Gitea responde, token ausente, repo clonado ignorado |

Variable útil: `GITOPS_SKIP_GIT_PUSH=1` saltea el paso que escribe en el repo.

Corridas verificadas: 3 completas consecutivas + ciclo frío + tras cleanup.

---

## 8. Limpieza

```bash
bash cleanup/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.cleanup.sh   # sólo lista
GITOPS_CLEANUP_CONFIRM=taskflow-gitops \
  bash cleanup/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.cleanup.sh
```

Orden (importa: si borrás ArgoCD primero, la Application puede recrear recursos
durante el borrado del namespace):

1. `Application` con cascade → borra los recursos que gestiona
2. `helm uninstall argocd` + namespace `taskflow-argocd`
3. Namespace `taskflow-gitops-app` (si quedó)
4. Repo `taskflow/taskflow-gitops-lab` en Gitea (**sólo ese**)
5. CRDs de ArgoCD **sólo** si su annotation `meta.helm.sh/release-namespace`
   apunta a `taskflow-argocd`
6. Directorio `/tmp/lab-infra-gitops` (con guarda de propiedad)

> **Los CRDs son cluster-scoped y sobreviven al `helm uninstall`.** Si no se
> borran, la próxima instalación en **otro** namespace falla con:
> `CustomResourceDefinition "applications.argoproj.io" exists and cannot be
> imported: annotation validation error: key
> "meta.helm.sh/release-namespace" must equal "taskflow-argocd"`. Por eso el
> cleanup los elimina (y por eso comprueba a quién pertenecen antes).

Probado: sin token no borra nada; con token borra todo; tercera corrida
idempotente; con marca de propiedad ajena **se niega** y preserva el archivo.

---

## 9. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `InvalidSpecError: project default does not exist` | Instalación sin `server` | Crear el `AppProject` a mano |
| `Unknown/Unknown` para siempre | Sin `AppProject`, error de credenciales, o repo inalcanzable | `kubectl get application -o jsonpath='{.status.conditions}'` |
| `repository not found` / `authentication required` | Secret de repo mal tipado o URL con IP equivocada | Verificar label `secret-type=repository` y la IP real |
| `connection refused` al clonar desde el pod | Gitea no está en la red del cluster | `docker network connect k3d-tf-lab taskflow-gitea-server` |
| El sync no llega nunca | Sin webhook, esperando el ciclo | `argocd.argoproj.io/refresh=normal` o bajar `timeout.reconciliation` |
| `CRD ... exists ... release-namespace` | CRDs residuales de otro namespace | Borrar los CRDs huérfanos |
| El drift "no se revierte" | `selfHeal: false` | Habilitarlo |
| Recurso borrado de Git sigue vivo | `prune: false` | Habilitar `prune: true` |
| `kubectl apply` "funciona" y luego se revierte | `selfHeal: true` (correcto) | Cambiar por commit en Git |
