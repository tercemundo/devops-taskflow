# Solución — `02_lab_build_push_registry.sh`

**Script generador:** `scripts/10_app_integrador/02_lab_build_push_registry.sh`
**Escenario creado en:** `/tmp/lab-app-build`
**Tema:** construir las **imágenes** de los tres servicios y publicarlas en un
**registry local** con un **tag inmutable** (el SHA del commit), no con
`latest`.

> **Alcance.** El generador deja `build-push.sh` e `inspect.sh`; el build y el
> push los ejecuta la `answers.sh` (o el alumno). No toca el clúster: eso es el
> lab 03. Cleanup con `APP_CLEANUP_CONFIRM=/tmp/lab-app-build`.

---

## 1. Por qué un tag inmutable

Un tag es una **etiqueta móvil**: `taskflow-api:latest` hoy puede ser el commit
`a1b2c3` y mañana `d4e5f6`. Si el clúster corre `latest`, no hay forma de saber
qué código tiene desplegado —ni de volver atrás con certeza—.

```text
   git commit ──► docker build -t registry/taskflow-api:<SHA> ──► push
                          │
                          └── el tag ES el SHA: tag y código son 1:1
```

| Estrategia | Qué garantiza |
|---|---|
| `latest` | Nada. Dos builds distintos comparten nombre. |
| `v1.2.0` (semver) | Orden, pero puede repuntarse a otro commit. |
| `<SHA del commit>` | **Trazabilidad total**: el tag identifica el código. |
| `<digest sha256:...>` | Inmutable de verdad: un tag puede moverse, un digest no. |

> **Tag por SHA vs digest.** El tag por SHA es legible y trazable; el digest es
> la identidad criptográfica real. En el `answers.sh` se verifica **ambos**: el
> tag existe y el registry devuelve un digest para él.

---

## 2. Construir: tres imágenes, un solo comando

```bash
TAG="$(git -C /home/devops/devops-taskflow rev-parse --short HEAD)"
docker build -t 127.0.0.1:5000/taskflow-api:$TAG   app/backend-api
docker build -t 127.0.0.1:5000/taskflow-audit:$TAG app/audit-worker
docker build -t 127.0.0.1:5000/taskflow-web:$TAG   app/frontend
```

| Imagen | Base | Técnica | Tamaño aprox. |
|---|---|---|---|
| `taskflow-api` | `python:3.12-slim` | multi-stage + venv | ~75 MB |
| `taskflow-audit` | `python:3.12-slim` | multi-stage + venv | ~63 MB |
| `taskflow-web` | `node:20` → `nginx:alpine` | multi-stage SPA | ~20 MB |

> **Por qué multi-stage.** El `frontend` compila con Node pero **no** lleva Node
> al runtime: la segunda etapa copia sólo `dist/` a nginx. Los servicios Python
> instalan dependencias en un venv aislado que se copia tal cual, y el
> contenedor final corre con un usuario sin privilegios (`UID 1001`).

---

## 3. Publicar y verificar el digest

```bash
docker push 127.0.0.1:5000/taskflow-api:$TAG
curl -s http://127.0.0.1:5000/v2/taskflow-api/tags/list
# {"name":"taskflow-api","tags":["4e42f0f","1.0.0"]}
```

El digest se pide al registry, no al daemon local:

```bash
curl -s -D - -o /dev/null \
  -H 'Accept: application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.v2+json' \
  http://127.0.0.1:5000/v2/taskflow-api/manifests/$TAG \
  | grep -i docker-content-digest
# Docker-Content-Digest: sha256:8e2143ee...
```

> **Detalle que costó un 404.** Docker moderno publica la imagen como **OCI
> index** (manifest list). Si se pide sólo el `Accept` de Docker v2, el registry
> responde:
> `404 MANIFEST_UNKNOWN: OCI index found, but accept header does not support OCI indexes`.
> Hay que ofrecer también el `Accept` de OCI index. Un `curl` que "antes
> funcionaba" falla cuando cambia el formato de manifest: siempre conviene
> incluir los tres `Accept` en la lista.

---

## 4. El pull real, no sólo el push

Publicar no garantiza que la imagen se pueda **bajar**. El `answers.sh` borra la
copia local y vuelve a bajarla del registry:

```bash
docker rmi 127.0.0.1:5000/taskflow-audit:$TAG
docker pull 127.0.0.1:5000/taskflow-audit:$TAG   # debe funcionar
```

> **Por qué importa.** En el lab 03 el clúster baja la imagen desde el registry.
> Si el push dejó capas incompletas o el registry no las sirve, el `push`
> "exitoso" esconde un `ImagePullBackOff` futuro. Probar el pull cierra el
> círculo antes de desplegar.

Y se comprueba que el contenedor **arranca y responde**:

```text
docker run -d registry/taskflow-audit:$TAG  →  GET /health/live  →  {"status":"ok"}
```

---

## 5. Reproducibilidad: por qué el digest cambia

Se reconstruye la misma imagen y se compara el digest. Casi siempre **cambia**:

```text
AVISO: el digest cambió entre builds (esperado sin BuildKit reproducible)
```

La razón es que Docker escribe `CreatedAt` en cada capa. Dos builds del mismo
código en segundos distintos generan capas con timestamps distintos. La
reproducibilidad bit-a-bit requiere `SOURCE_DATE_EPOCH` y BuildKit con
`rewrite-timestamp`:

```dockerfile
# syntax=docker/dockerfile:1.7
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/root/.cache ...
```

> **Lo que sí importa acá.** El digest estable **por push** (mientras no se
> reconstruya) es lo que el clúster baja consistentemente. La reproducibilidad
> bit-a-bit es un objetivo extra, no un requisito del lab.

---

## 6. Verificaciones del `answers.sh`

| # | Verificación |
|---|---|
| 1 | Escenario y marca de propiedad |
| 2 | Registry responde en `127.0.0.1:5000` |
| 3 | Las 3 imágenes se construyen y publican |
| 4 | El tag (SHA) aparece en `tags/list` de los 3 repos |
| 5 | El registry devuelve **digest** para cada tag |
| 6 | Reproducibilidad: reporta si el digest cambió (informativo) |
| 7 | **Pull real**: se borra local y se baja del registry |
| 8 | El contenedor arranca y responde `/health/live` |
| 9 | Tamaño de cada imagen |

```text
RESULTADO: todas las verificaciones OK
```

---

## 7. Tamaños: qué mirar

```text
taskflow-api:   75 MB
taskflow-audit: 63 MB
taskflow-web:   20 MB   ← la más chica: nginx alpine + estáticos
```

| Señal | Qué significa |
|---|---|
| `api` > `audit` | `api` arrastra `pymysql`, `cryptography`, `sqlalchemy` |
| `web` ~20 MB | Node **no** está en el runtime: sólo `dist/` + nginx |
| Una imagen de >1 GB | Se copió `node_modules`/`.venv` al contexto (falta `.dockerignore`) |

Por eso cada servicio tiene su `.dockerignore`: sin él, `node_modules/` o
`__pycache__/` viajan al build y la imagen engorda sin motivo.

---

## 8. Limpieza

```bash
# sólo lista
bash cleanup/10_app_integrador/02_lab_build_push_registry.cleanup.sh

# borra el escenario
APP_CLEANUP_CONFIRM=/tmp/lab-app-build \
  bash cleanup/10_app_integrador/02_lab_build_push_registry.cleanup.sh

# además borra las imágenes locales del tag actual (no si están en uso)
APP_CLEANUP_CONFIRM=/tmp/lab-app-build APP_CLEANUP_IMAGES=1 \
  bash cleanup/10_app_integrador/02_lab_build_push_registry.cleanup.sh
```

- Una imagen en uso por cualquier contenedor **no se borra**.
- No corre un GC del registry: eso podría recolectar blobs de otros labs.

---

## 9. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `404 MANIFEST_UNKNOWN: OCI index...` | Falta el `Accept` de OCI index | Incluir los tres `Accept` |
| `denied: requested access to the resource` | El ref no incluye el registry | Usar `127.0.0.1:5000/...` |
| `connect: connection refused` al push | El registry no está arriba | Levantar el stack del módulo 06 |
| Imagen de 1 GB | Falta `.dockerignore` | Excluir `node_modules`, `.venv`, `dist` |
| El contenedor no responde | La app no escucha en `0.0.0.0` | `uvicorn --host 0.0.0.0` |
| El digest cambia entre builds | Timestamps de capa | Esperado; usar BuildKit reproducible si se necesita |

---

## 10. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| Registry local sin auth | Registry con auth, TLS y escaneo de vulnerabilidades |
| Push manual | El CI (lab 01) construye y empuja en cada merge |
| Sin firma | Imágenes firmadas (cosign) + verificación en el admission |
| Sin escaneo | `trivy`/`grype` en el pipeline, falla ante CVEs críticas |
| Un solo tag | Tags inmutables + retención + GC programado |
| `linux/amd64` | Multi-arch (`buildx`) si hay nodos de otra arquitectura |
