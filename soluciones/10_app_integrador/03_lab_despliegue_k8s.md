# Solución — `03_lab_despliegue_k8s.sh`

**Script generador:** `scripts/10_app_integrador/03_lab_despliegue_k8s.sh`
**Escenario creado en:** `/tmp/lab-app-k8s`
**Tema:** llevar los tres servicios del lab 02 al **clúster real** con
manifiestos de Kubernetes: Namespace, ConfigMap, Secret, MariaDB (StatefulSet +
PVC), Deployments, Services y probes. **Todavía sin Ingress**: el acceso es por
`port-forward` o desde dentro del clúster.

> **Alcance.** El generador deja `core.yaml`, `deploy.sh` y `smoke.sh`. La
> `answers.sh` aplica y **verifica sobre el clúster**. El Ingress es el lab 04.
> Cleanup con `APP_CLEANUP_CONFIRM=taskflow-app`.

---

## 1. Los objetos, y por qué cada uno

```text
namespace taskflow-app
├── ConfigMap app-config        AUDIT_URL, DB_HOST, DB_NAME   (no secreto)
├── Secret db-credentials       MARIADB_*                     (credenciales)
├── StatefulSet mariadb + PVC   datos persistentes
├── Service mariadb (headless)  DNS estable para el StatefulSet
├── Deployment backend-api ×2   + Service backend-api:8000
├── Deployment audit-worker     + Service audit-worker:8001
└── Deployment frontend         + Service frontend:8080
```

| Objeto | Por qué ese tipo |
|---|---|
| **StatefulSet** para MariaDB | Necesita identidad estable y un volumen propio por réplica |
| **Deployment** para los servicios | Son stateless: escalan y se reemplazan sin identidad |
| **Service headless** para MariaDB | `clusterIP: None`: el DNS resuelve al pod, no a un VIP |
| **ConfigMap vs Secret** | Lo no-secreto va al ConfigMap; las credenciales, al Secret |

> **MariaDB no es un Deployment.** Un Deployment trata los pods como ganado
> intercambiable; MariaDB necesita un nombre y un disco estables. El StatefulSet
> le da `mariadb-0` y su PVC `data-mariadb-0`, que sobrevive a un reinicio del
> pod.

---

## 2. ConfigMap vs Secret: la separación que importa

```yaml
# ConfigMap app-config  (visible en kubectl get cm -o yaml)
AUDIT_URL: "http://audit-worker:8001"
DB_HOST: "mariadb"
DB_NAME: "taskflow"
```

```yaml
# Deployment backend-api: las credenciales vienen del Secret
env:
  - name: DB_USER
    valueFrom:
      secretKeyRef: {name: db-credentials, key: MARIADB_USER}
  - name: DB_PASS
    valueFrom:
      secretKeyRef: {name: db-credentials, key: MARIADB_PASSWORD}
```

> **Por qué el Secret no va en el manifiesto.** Un `Secret` versionado en Git es
> una contraseña en texto claro (base64 **no** es cifrado). En el lab se crea
> aparte con `kubectl create secret`; en producción lo genera un gestor de
> secretos (el módulo 09 lo hace con External Secrets + Vault).

La `answers.sh` verifica explícitamente que `DB_USER`/`DB_PASS` referencian
`db-credentials` y **no** están escritos como `value:` plano en el Deployment.

---

## 3. readiness vs liveness: dos preguntas distintas

```yaml
readinessProbe:
  httpGet: {path: /health/ready, port: http}   # ¿puede recibir tráfico?
livenessProbe:
  httpGet: {path: /health/live, port: http}    # ¿está vivo el proceso?
```

| Probe | Si falla | Qué NO debe hacer |
|---|---|---|
| **readiness** | El pod sale del Service (deja de recibir tráfico) | No reinicia el pod |
| **liveness** | kubelet **reinicia** el contenedor | No debe depender de servicios externos |

> **El error clásico.** Poner la dependencia de la base de datos en el
> **liveness**: si MariaDB tarda, el liveness falla, kubelet reinicia el backend
> en bucle (`CrashLoopBackOff`) justo cuando sólo había que esperar. La
> dependencia de la DB va en el **readiness** (`/health/ready` hace `SELECT 1`);
> el liveness sólo pregunta si el proceso responde.

Por eso `/health/ready` ejecuta `SELECT 1` **y** garantiza que el esquema exista,
mientras `/health/live` devuelve `{"status":"alive"}` sin tocar la DB.

---

## 4. El bug que sólo aparece con MariaDB lenta

Al desplegar, el backend arrancaba antes que MariaDB estuviera lista. El
`startup` atrapaba el error de `create_all()` y **no reintentaba**:

```text
readiness: 200 (SELECT 1 funciona)
POST /api/tasks: 500  Table 'taskflow.tasks' doesn't exist
```

El readiness decía "listo" pero la tabla no existía. El fix fue una
inicialización **perezosa** del esquema:

```python
_schema_engines = set()

def ensure_schema(bind=None):
    bind = bind if bind is not None else engine
    key = str(bind.url)
    if key in _schema_engines:
        return
    Base.metadata.create_all(bind=bind)
    _schema_engines.add(key)

@app.get("/health/ready")
def readiness(db: Session = Depends(get_db)):
    db.execute(text("SELECT 1"))
    ensure_schema(db.get_bind())   # el esquema también es parte del "ready"
    return {"status": "ready"}
```

> **La lección.** "La DB responde" (`SELECT 1`) no es lo mismo que "la app puede
> trabajar" (las tablas existen). El readiness debe reflejar la condición real
> para servir tráfico, no sólo que el socket abra. Y se indexa por motor para
> que los tests (SQLite) y el runtime (MariaDB) no compartan bandera.

---

## 5. Acceso sin Ingress: `port-forward`

Antes del lab 04 no hay Ingress. Se prueba el flujo real con un túnel al Service
del frontend, que hace `proxy /api/ → backend`:

```bash
kubectl -n taskflow-app port-forward svc/frontend 18090:8080 &
curl -s http://127.0.0.1:18090/                        # SPA
curl -s -X POST -H 'Content-Type: application/json' \
  -d '{"title":"hola"}' http://127.0.0.1:18090/api/tasks
curl -s http://127.0.0.1:18090/api/tasks
kubectl -n taskflow-app logs -l app=audit-worker --tail=5
```

```text
- SPA:     200
- crear:   {"id":1,"title":"hola","done":false}
- listar:  [{"id":1,"title":"hola","done":false}]
- audit:   [AUDIT] TASK_CREATED -> Task #1: hola
```

> **Por qué al Service y no al pod.** Un `port-forward svc/...` usa el balanceo
> de Kubernetes y sobrevive a que un pod se reemplace; al pod directo (`pod/x`)
> se corta si el pod muere. Para probar el *servicio*, se apunta al Service.

---

## 6. Rolling update sin downtime

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1         # puede crear 1 pod extra
    maxUnavailable: 0   # nunca deja menos de los deseados
```

Con `maxUnavailable: 0`, Kubernetes **primero** levanta el pod nuevo y espera
que esté `Ready` **antes** de bajar el viejo. Si el nuevo nunca llega a `Ready`,
el rollout se frena y el servicio sigue en la versión anterior: un mal deploy no
tumba el servicio.

> **`maxUnavailable: 0` depende del readiness.** Sin un readiness correcto,
> Kubernetes considera "listo" al pod nuevo demasiado pronto y baja el viejo con
> el reemplazo todavía sin servir. Es la misma probe del punto 3: todo el
> mecanismo de rollout se apoya en ella.

---

## 7. Verificaciones del `answers.sh`

| # | Verificación |
|---|---|
| 1 | Escenario y clúster responden |
| 2 | `deploy.sh` aplica y espera |
| 3 | Los 9 objetos base existen |
| 4 | Todo `Ready` (rollout status real) |
| 5 | Las 3 imágenes usan el tag pedido (no `latest`) |
| 6 | PVC de MariaDB `Bound` |
| 7 | El Secret tiene las claves (sin mostrar valores) |
| 8 | `DB_USER`/`DB_PASS` vienen del Secret |
| 9 | readiness=`/health/ready`, liveness=`/health/live` |
| 10 | Flujo real por port-forward: SPA, POST, GET persistido |
| 11 | El evento llega al audit-worker |
| 12 | `maxUnavailable=0` en el backend |

```text
RESULTADO: todas las verificaciones OK
```

---

## 8. Limpieza

```bash
# sólo lista
bash cleanup/10_app_integrador/03_lab_despliegue_k8s.cleanup.sh

# borra el namespace completo + escenario
APP_CLEANUP_CONFIRM=taskflow-app \
  bash cleanup/10_app_integrador/03_lab_despliegue_k8s.cleanup.sh
```

- Sólo borra `taskflow-app` si tiene la etiqueta `taskflow.io/lab-owner=10_app_integrador`.
- El borrado del namespace arrastra el PVC de MariaDB (los datos se van).
- No toca `monitoring`, Gitea, argocd ni ESO.

---

## 9. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `ImagePullBackOff` | El nodo no alcanza el registry | Lab 00: conectar registry + `certs.d` |
| `CrashLoopBackOff` del backend | DB en el liveness (error clásico) | Mover la dependencia al readiness |
| readiness 200 pero POST da 500 | Esquema no creado | Inicialización perezosa (`ensure_schema`) |
| MariaDB `Pending` | PVC sin `storageClass` | `storageClassName: local-path` |
| `Table doesn't exist` intermitente | Backend arranca antes que MariaDB | readiness con `ensure_schema` |
| El Secret "no existe" | Se aplicó el manifiesto sin crearlo | `deploy.sh` lo crea aparte, idempotente |
| `port-forward` se corta | Se apuntó al pod, que se reinició | Apuntar al Service |

---

## 10. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| MariaDB de 1 réplica | Operador (ej. MariaDB Operator) con réplicas y failover |
| Secret creado a mano | External Secrets / Sealed Secrets / Vault |
| `local-path` (disco del nodo) | StorageClass de red (Ceph, EBS) con réplicas |
| Sin límites afinados | `requests`/`limits` por profiling + VPA/HPA |
| `replicas: 2` fijo | HPA por CPU/memoria o métricas de negocio |
| Un namespace | Namespaces por entorno + NetworkPolicies |
| Sin PDB | `PodDisruptionBudget` para sobrevivir a drenajes del nodo |
