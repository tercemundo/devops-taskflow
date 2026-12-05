# Solución — `02_lab_helm_dependencias_hooks_y_test.sh`

**Script generador:** `scripts/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.sh`
**Escenario creado en:** `/tmp/lab-infra-helm-deps`
**Tema:** chart paraguas con **subchart local**, `helm dependency build`,
`Chart.lock`, **hooks** (`pre-install` / `post-install` / `test`) y `helm test`.

> **Alcance.** Sólo crea el namespace `taskflow-helm-deps`. La "base de datos"
> del subchart es un `Secret` + `Service` simulados (sin pods reales), así que
> no consume recursos. Cleanup con `HELM_CLEANUP_CONFIRM=taskflow-helm-deps`.

---

## 1. Chart paraguas + subchart local

```text
parent/                          # chart raíz (umbrella)
├── Chart.yaml                   # dependencies: db (file://charts/db)
├── Chart.lock                   # generado por dependency build
├── values.yaml                  # api.*  +  db.*
├── charts/
│   ├── db/                      # subchart en fuente
│   │   ├── Chart.yaml
│   │   ├── values.yaml
│   │   └── templates/{secret,service,_helpers}.yaml
│   └── db-0.1.0.tgz             # empaquetado por dependency build
├── templates/
│   ├── deployment.yaml
│   ├── hook-pre-install.yaml
│   ├── hook-post-install.yaml
│   └── tests/test-connection.yaml
└── state/                       # salidas de las verificaciones
```

`parent/Chart.yaml`:

```yaml
dependencies:
  - name: db
    version: 0.1.0
    repository: "file://charts/db"     # LOCAL: no requiere red ni repo
```

> **`file://` es clave.** Un `repository: https://...` obliga a tener red y un
> `helm repo add`. Con `file://` la dependencia vive en el repo del lab y
> `helm dependency build` funciona offline. Es el patrón habitual para
> subcharts compartidos dentro de la misma organización.

---

## 2. `dependency list` → `build` → `Chart.lock`

```bash
cd /tmp/lab-infra-helm-deps
helm dependency list parent/
```

```text
NAME  VERSION  REPOSITORY        STATUS
db    0.1.0    file://charts/db  unpacked
```

```bash
helm dependency build parent/         # usa Chart.lock (reproducible)
# o, para recalcular el lock:
helm dependency update parent/
```

```text
Saving 1 charts
Deleting outdated charts
```

`parent/Chart.lock`:

```yaml
dependencies:
- name: db
  repository: file://charts/db
  version: 0.1.0
digest: sha256:b1e0ef71...
generated: "2026-12-05T01:05:21-03:00"
```

| Comando | Qué hace | Cuándo usarlo |
|---|---|---|
| `dependency list` | Sólo muestra el estado | Diagnóstico |
| `dependency build` | Instala exactamente lo que dice `Chart.lock` | CI (reproducible) |
| `dependency update` | Recalcula versiones y regenera `Chart.lock` | Tras cambiar versiones |

> **En CI usá `build`, no `update`.** `build` respeta el lock: misma entrada,
> mismo resultado. `update` puede traerte una versión nueva sin que te des
> cuenta. **Commiteá `Chart.lock`.**

---

## 3. Propagación de values al subchart

`parent/values.yaml`:

```yaml
api:
  replicaCount: 1

db:                       # la CLAVE es el nombre del subchart
  dbName: taskflow
  dbPassword: "placeholder-cambiame"
```

Reglas:

- En el padre, los values de un subchart van **anidados bajo el nombre del
  subchart** (`db:`).
- El subchart los ve como sus values de primer nivel (`{{ .Values.dbName }}`).
- `--set db.dbName=otra` desde la CLI funciona igual (precedencia máxima).
- El subchart **sí** tiene su propio `values.yaml` con defaults: el padre sólo
  sobreescribe lo que declara.

```bash
helm template demo parent/ --namespace taskflow-helm-deps | grep -A2 'DB_HOST'
```

```yaml
- name: DB_HOST
  value: demo-db          # nombre del Service del subchart, prefijado por el release
```

> **El nombre no se hereda solo.** El Service del subchart se llama
> `{{ .Release.Name }}-db`, no `db`. Por eso el Deployment del padre usa
> `demo-db`: si pusieras `db` a mano, el DNS fallaría.

---

## 4. Hooks: cuándo corre cada cosa

```yaml
metadata:
  annotations:
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation
```

| Hook | Cuándo corre | Ejemplo del lab |
|---|---|---|
| `pre-install` / `pre-upgrade` | **Antes** de crear/actualizar recursos | ConfigMap con "migraciones previas" |
| `post-install` / `post-upgrade` | **Después** de crear todos los recursos | Job de smoke test |
| `test` | Sólo con `helm test` | Pod que valida el subchart |
| `pre-delete` / `post-delete` | Al desinstalar | Backup antes de borrar |

**`hook-weight`**: orden entre hooks del mismo tipo. **Menor = antes**
(`-5` corre antes que `5`).

**`hook-delete-policy`**:

| Valor | Qué hace |
|---|---|
| `before-hook-creation` | Borra el hook anterior antes de crear el nuevo (evita colisiones en upgrades) |
| `hook-succeeded` | Borra el recurso si terminó bien |
| `hook-failed` | Borra el recurso si falló |

> **Los hooks NO son parte del release.** No aparecen en `helm get manifest`,
> no los revierte `helm rollback` y no se borran con `helm uninstall` si usás
> `hook-succeeded`/`hook-failed`. Usá `before-hook-creation` para no acumular
> Jobs fallidos en cada upgrade.

Orden real observado en el `helm install`:

```text
1. hook pre-install (weight -5)   → ConfigMap demo-taskflow-umbrella-preinstall
2. Secret del subchart            → demo-db
3. Service del subchart           → demo-db
4. Deployment del padre           → demo-taskflow-umbrella-api
5. hook post-install (weight 5)   → Job ...-postinstall  → Complete
```

---

## 5. `helm test`

```bash
helm test demo -n taskflow-helm-deps
```

```text
TEST SUITE:     demo-taskflow-umbrella-test-connection
Last Started:   ...
Last Completed: ...
Phase:          Succeeded
```

Logs del pod de test:

```text
Comprobando el Service del subchart: demo-db.taskflow-helm-deps.svc.cluster.local
Comprobando la DB configurada: taskflow
OK: subchart y valores propagados correctamente
```

Detalles que hacen fallar este test si te equivocás:

| Error | Causa |
|---|---|
| `Phase: Failed` con `NXDOMAIN` | Buscaste `db` en vez de `<release>-db` |
| `Phase: Failed` tras cambiar la plantilla | `helm test` usa el manifiesto **guardado en la revisión**: hay que `helm upgrade` primero |
| `pod not ready` | El Pod de test corre como hook: no espera a que haya endpoints |

> **Trampa real que encontramos:** `helm test` ejecuta el manifiesto de la
> revisión desplegada, **no** el chart del disco. Si editás
> `templates/tests/*` y corrés `helm test` sin `upgrade`, sigue usando la
> versión vieja. Por eso el `.answers.sh` hace `helm upgrade` antes del test.

---

## 6. Validación con las respuestas

```bash
bash scripts/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.sh
REQUIRE_HELM=1 \
  bash soluciones/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.answers.sh
```

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, helm, kubectl, cluster |
| 1 | Dependencia `file://`, subchart con values propio, `Chart.lock` con digest, `.tgz` empaquetado |
| 2 | Lint 0 failed; render con Secret/Service del subchart, prefijo `demo-db`, hooks con pesos -5/5 |
| 3 | Install; ConfigMap del pre-install, Secret y Service del subchart, Job post-install `Complete` |
| 4 | `helm test` exit 0, `Phase Succeeded`, FQDN resuelto y `dbName` propagado |
| 5 | Alcance: todo en `taskflow-helm-deps`, monitoring y kube-system intactos, sin secretos reales |

Corridas verificadas: 3 seguidas + ciclo frío + tras cleanup.

---

## 7. Limpieza

```bash
bash cleanup/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.cleanup.sh
```

- **Sin token:** desinstala el release y **preserva** el namespace.
- **Con `HELM_CLEANUP_CONFIRM=taskflow-helm-deps`:** borra el namespace y el
  directorio.
- Idempotente; con marca ajena **se niega** y preserva (probado).
- **No toca** `monitoring`, `kube-system`, Gitea ni otros namespaces.

> Los hooks del release (`ConfigMap`, `Job`) se borran con el namespace. Un
> `Job` con `hook-succeeded` sobreviviría a `helm uninstall`, pero muere igual
> al eliminar el namespace.

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `found in Chart.yaml, but missing in charts/ directory` | No corriste `dependency build` | `helm dependency build parent/` |
| `Chart.lock is out of sync` | Cambiaste `Chart.yaml` | `helm dependency update parent/` |
| `values` del subchart vacíos | Clave sin el nombre del subchart | Anidar bajo `db:` |
| DNS `NXDOMAIN` | Usaste `db` en vez de `<release>-db` | Prefijar con `.Release.Name` |
| Hooks se acumulan | Falta `hook-delete-policy` | `before-hook-creation` |
| `helm test` no refleja cambios | Usa el manifiesto de la revisión | `helm upgrade` y después `helm test` |
| Hooks no se revierten con rollback | Los hooks no son parte del release | Reinstalar limpio si hace falta |
