# Solución — `02_lab_docker_build_y_push_dockerhub.sh`

**Script generador:** `scripts/06_cicd/02_lab_docker_build_y_push_dockerhub.sh`  
**Escenario creado en:** `/tmp/lab-cicd-dockerhub`  
**Tema:** `docker build`, tags, contenedores no root, smoke tests y Gitea Container Registry.

> Se conservan el nombre histórico del lab y su `WORK_DIR`, pero la publicación
> ahora apunta **sólo a Gitea local**. La respuesta predeterminada construye y
> prueba localmente, sin login, push ni pull. Sólo `RUN_GITEA_LIVE=1` habilita un
> push/pull al registry local con un tag único.

---

## 1. Stack y nombres del registry

- Gitea **28.x** y runner `gitea/runner:5-dind` con Docker aislado.
- Red `taskflow-gitea-actions-net` y label `ubuntu-latest`.
- Workflow en `.gitea/workflows/container.yml`.
- Checkout exclusivamente con `uses: builtin:checkout`; build, login y push se
  hacen con **Docker CLI directo**, sin acciones Docker externas.

La misma imagen cambia de host según desde dónde se resuelva:

| Contexto | Registry | Referencia del repositorio |
|---|---|---|
| Host / respuesta live | `localhost:3000` | `localhost:3000/taskflow/taskflow-cicd-lab:TAG` |
| Job en la red del runner | `gitea:3000` | `gitea:3000/taskflow/taskflow-cicd-lab:TAG` |

El runtime secreto está fuera del repo en
`/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env`. Incluye usuario y
contraseña de administración, `GITEA_TOKEN` (PAT local), ambas URLs, ambos hosts
de registry y `GITEA_REPO_OWNER=taskflow`. El modo local no lo lee; el live lo
exige y valida sin imprimir valores.

---

## 2. Generar el escenario

```bash
bash scripts/06_cicd/02_lab_docker_build_y_push_dockerhub.sh
cd /tmp/lab-cicd-dockerhub
find . -maxdepth 4 -type f | sort
```

```text
.
├── .gitea/workflows/container.yml
├── app.py
├── Dockerfile
├── .dockerignore
├── .gitignore
└── tests/
    ├── __init__.py
    └── test_app.py
```

La API usa sólo biblioteca estándar. `/healthz` responde `{"status":"ok"}`, `/`
identifica el servicio y una ruta desconocida devuelve 404. La función
`response_for` se prueba sin abrir puertos. El generador no construye imágenes ni
contacta Docker o Gitea y protege el directorio con `.taskflow-lab-owner`.

---

## 3. Tests unitarios y Dockerfile seguro

```bash
cd /tmp/lab-cicd-dockerhub
python3 -m unittest discover -v
```

El `Dockerfile` usa una sola etapa porque no hay dependencias que compilar:

```dockerfile
FROM python:3.12-alpine
RUN addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app app
WORKDIR /app
COPY --chown=10001:10001 app.py ./
USER 10001:10001
EXPOSE 8000
CMD ["python", "app.py"]
```

- La base Alpine reduce archivos innecesarios.
- `COPY` incluye únicamente `app.py`, no secretos ni todo el directorio.
- `USER 10001:10001` evita ejecutar como root.
- `ENV` desactiva bytecode y mantiene logs sin buffer.
- `EXPOSE` documenta el puerto, pero no lo publica.
- `.dockerignore` excluye Git, workflows, tests, auth aislada y registros live.
- La etiqueta `taskflow.lab` permite que answers y cleanup reconozcan sus propios
  recursos; no contiene credenciales.

---

## 4. Build, tag y smoke test local

### `docker build`

```bash
docker build --tag taskflow-cicd-dockerhub:local .
docker image inspect taskflow-cicd-dockerhub:local --format '{{.Config.User}}'
# Esperado: 10001:10001
```

El último `.` es el contexto de build. Construir sólo deja capas y una referencia
en el daemon: **no publica nada**. La respuesta comprueba además el usuario de la
imagen.

### Smoke test real

Un build exitoso no demuestra que la aplicación funcione. La respuesta inicia
`tf-cicd-dockerhub-smoke` con la etiqueta del lab y ejecuta dentro de ese mismo
contenedor una consulta Python a `http://127.0.0.1:8000/healthz`. Exige HTTP 200
y el JSON exacto durante un máximo acotado de reintentos.

No publica puertos en el host: `docker exec` entra a la red del contenedor y el
mismo mecanismo funciona con el Docker aislado del runner. Un `trap` elimina el
contenedor propio incluso si el smoke falla; nunca reemplaza un contenedor sin
la etiqueta del lab.

### `docker tag` y `docker push`

Una imagen puede tener varias referencias sin duplicar capas. Para Gitea se usa
el nombre totalmente calificado:

```text
localhost:3000/taskflow/taskflow-cicd-lab:lab-YYYYMMDDTHHMMSSZ-PID
```

`docker push IMAGEN:TAG` sube ese tag y las capas faltantes. El tag único evita
`latest` y permite identificar exactamente qué se publicó. El modo local no hace
`docker tag` remoto, login, push ni pull.

---

## 5. Workflow de Gitea Actions con Docker CLI

Archivo: `.gitea/workflows/container.yml`.

### Eventos, permisos y concurrencia

Se ejecuta en `push`, `pull_request` y `workflow_dispatch`. Tiene
`contents: read`, timeout de 20 minutos y concurrencia por workflow/ref. El job
corre tests, build y smoke en todos los eventos.

El entorno fija las convenciones internas:

```yaml
env:
  REGISTRY: gitea:3000
  IMAGE_REPOSITORY: taskflow/taskflow-cicd-lab
```

Cada paso construye la referencia con `$GITEA_SHA`, de modo que el tag queda
relacionado con el commit. No se usa `latest`.

### Build y smoke sin acciones externas

Después de `builtin:checkout`, el workflow ejecuta `python3 -m unittest`,
`docker build --tag` y un contenedor de smoke. El runner `gitea/runner:5-dind`
debe tener su Docker aislado ya configurado; el YAML no instala Docker, no abre
un daemon privilegiado nuevo ni modifica la red `taskflow-gitea-actions-net`.

### Secretos locales para publicar paquetes

En un repositorio Gitea donde se quiera ejecutar este workflow, configurar en
**Settings → Secrets and variables → Actions → Secrets**:

| Secreto | Contenido |
|---|---|
| `REGISTRY_USERNAME` | Usuario local autorizado sobre `taskflow` |
| `REGISTRY_TOKEN` | PAT local con alcance mínimo de escritura/lectura de packages |

El YAML contiene referencias `${{ secrets.REGISTRY_USERNAME }}` y
`${{ secrets.REGISTRY_TOKEN }}`, nunca valores. **No usa el `GITEA_TOKEN`
automático del job**, porque ese token no está destinado a publicar packages. El
PAT del workflow se llama deliberadamente `REGISTRY_TOKEN` y debe configurarse
aparte.

El paso de publicación tiene esta condición:

```yaml
if: >-
  ${{
    (gitea.event_name == 'push' && gitea.ref == 'refs/heads/main') ||
    gitea.event_name == 'workflow_dispatch'
  }}
```

Por tanto, en `main` o ejecución manual hace login y push; en PR u otras ramas
sólo build y smoke. El token llega por `--password-stdin` y `docker logout` se
ejecuta mediante `trap`. No se imprime ni se incorpora al `Dockerfile`.

---

## 6. Respuesta ejecutable local sin publicación

```bash
bash soluciones/06_cicd/02_lab_docker_build_y_push_dockerhub.answers.sh
```

Requisitos ya instalados: `python3`, `docker` y acceso al daemon. La respuesta:

1. Genera el escenario si falta y ejecuta los tres tests unitarios.
2. Verifica triggers, runner, timeout, concurrencia, `builtin:checkout`, Docker
   CLI, tag por commit y condiciones de publicación.
3. Rechaza acciones Docker externas, `latest`, `push --all-tags` y referencias a
   tokens automáticos.
4. Usa `DOCKER_CONFIG=/tmp/lab-cicd-dockerhub/.docker-config` con permisos
   `0700`; nunca reutiliza ni modifica la auth Docker global.
5. Construye `taskflow-cicd-dockerhub:local`, comprueba `USER 10001:10001` y
   ejecuta el smoke test.
6. Elimina el contenedor y termina sin leer `gitea.env` ni consultar Gitea.

La imagen local queda disponible para inspección hasta ejecutar el cleanup.

---

## 7. Modo live opcional: push y pull en Gitea Registry

> Esta sección modifica el registry local. Requiere que el PAT local tenga el
> alcance de packages necesario. No ejecuta el workflow ni publica fuera del
> stack.

```bash
RUN_GITEA_LIVE=1 \
  bash soluciones/06_cicd/02_lab_docker_build_y_push_dockerhub.answers.sh
```

Si falta el runtime, falla antes de build, login o push con un mensaje claro; la
validación offline sigue funcionando sin ese archivo. En live, después de los
tests, build y smoke:

1. Genera `lab-YYYYMMDDTHHMMSSZ-PID` y la referencia
   `localhost:3000/taskflow/taskflow-cicd-lab:TAG`.
2. Registra esa referencia no secreta en `.live-images`.
3. Hace login con `GITEA_ADMIN_USER` y el PAT `GITEA_TOKEN` mediante stdin. La
   auth queda sólo en la Docker config aislada de `WORK_DIR`.
4. Publica exactamente ese tag, quita sólo su referencia local y ejecuta
   `docker pull` para resolver el manifiesto desde Gitea.
5. Repite el smoke test sobre la imagen descargada y hace logout. Un `trap`
   también intenta logout y limpieza si algo falla.

El artefacto remoto se conserva al terminar. El `GITEA_TOKEN` del archivo es un
PAT para esta operación del host; no debe confundirse con el token automático
`GITEA_TOKEN` de un job, que el workflow no utiliza para packages.

---

## 8. Limpieza local y retiro opt-in del registry

### Predeterminada: conserva los artefactos remotos

```bash
bash cleanup/06_cicd/02_lab_docker_build_y_push_dockerhub.cleanup.sh
```

Es idempotente y aplica guardas. Elimina:

- `tf-cicd-dockerhub-smoke`, si pertenece al lab;
- `taskflow-cicd-dockerhub:local`;
- los tags Gitea **sólo como referencias del daemon local**, si aparecen en
  `.live-images` y respetan el formato estricto;
- `/tmp/lab-cicd-dockerhub`, incluida su Docker config aislada, si conserva la
  marca de propiedad.

`docker rmi localhost:3000/...:TAG` no elimina el artefacto remoto. El cleanup no
usa `prune` ni borra imágenes o contenedores ajenos.

### Opt-in adicional: elimina sólo los tags registrados

```bash
CLEANUP_GITEA_LIVE=1 \
  bash cleanup/06_cicd/02_lab_docker_build_y_push_dockerhub.cleanup.sh
```

Antes de limpiar localmente, valida todas las líneas de `.live-images` y ejecuta
`DELETE /api/v1/packages/taskflow/container/taskflow-cicd-lab/TAG` para cada tag
exacto. Un `404` se considera ya limpio. Nunca borra el paquete completo ni tags
que no hayan sido registrados por este lab. Si la API falla, conserva `WORK_DIR`
para reintentar; si Docker no está disponible y quedan tags locales, también
conserva el registro.

---

## Apéndice corto: diferencia con Docker Hub (sin publicación externa)

Docker Hub usaría una referencia como `docker.io/USUARIO/IMAGEN:TAG`, un usuario
y access token de Docker Hub, y resolución DNS/red hacia ese servicio público.
Gitea Registry usa `localhost:3000/taskflow/...` desde el host,
`gitea:3000/taskflow/...` desde jobs y un PAT Gitea con alcance de packages.
Los nombres de secretos también son independientes: este lab define
`REGISTRY_USERNAME`/`REGISTRY_TOKEN` para Gitea, no credenciales Docker Hub.

Este apéndice es sólo comparativo: el generador, answers y cleanup **no inician
sesión, no consultan ni publican en Docker Hub ni en otro registry externo**.
