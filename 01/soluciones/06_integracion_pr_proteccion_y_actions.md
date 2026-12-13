# Solución — `06_integracion_pr_proteccion_y_actions.sh`

**Script generador:** `01/scripts/06_integracion_pr_proteccion_y_actions.sh`
**Escenario creado en:** `/tmp/lab-git-06-integracion/proyecto`
**Repo del lab:** `taskflow/mi-app-gitea-ci`
**Tema:** el workflow `.gitea/workflows/ci.yml`, el runner local, protección de
rama, flujo rama → Pull Request → merge y la API de Gitea.

Es el **ejercicio de integración** del módulo: junta ramas (04), remoto y
autenticación (05) y le agrega CI con Actions.

---

## 0. Generar el escenario

```bash
bash 01/scripts/06_integracion_pr_proteccion_y_actions.sh
```

Deja:

- `app.py` con `sumar()` y una suite en `tests/`;
- `.gitea/workflows/ci.yml` que corre en `push` y `pull_request`;
- repo creado en Gitea (`taskflow/mi-app-gitea-ci`) **y el stack + runner**
  levantados (usa `04/scripts/00_setup_gitea_local.sh` si hace falta).

El workflow:

```yaml
name: taskflow-lab-01-ci
on:
  push:
  pull_request:
permissions:
  contents: read
jobs:
  unittest:
    name: unittest
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: builtin:checkout          # acción built-in: sin red a terceros
      - run: python3 -m unittest discover -v   (shell: bash)
```

> `builtin:checkout` es la forma de Gitea de bajar el repo **sin descargar
> acciones externas** (el laboratorio no necesita salida a Internet).
> Los jobs corren en la imagen oficial del runner
> (`docker.gitea.com/runner-images:ubuntu-latest`), que ya está en el DinD.

---

## 1. Stack y runner

```bash
curl -fsS http://localhost:3000/api/healthz
curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
     http://localhost:3000/api/v1/admin/actions/runners
```

El runner `taskflow-docker-01` debe estar `online` con labels
`ubuntu-latest, linux, lab-host`. Sin runner, ningún run arranca.

Verificación sin credenciales de admin: `GET /api/v1/repos/<owner>/<repo>`
incluye `"has_actions": true`.

## 2. Publicar `main` y ver nacer el run

```bash
cd /tmp/lab-git-06-integracion/proyecto
git remote add origin http://localhost:3000/taskflow/mi-app-gitea-ci.git
export GIT_ASKPASS=... GIT_TERMINAL_PROMPT=0     # lo prepara el escenario
git push -u origin main
```

El push dispara el workflow. Consultalo:

```bash
curl -fsS -H "Authorization: token $GITEA_TOKEN" \
  "http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/actions/runs?limit=10"
```

Cada run trae `status` (`queued`, `in_progress`, `completed`) y `conclusion`
(`success`, `failure`, `cancelled`). Para ver el log: el endpoint
`…/actions/runs/<id>/logs` devuelve un **ZIP**.

## 3. Proteger `main`: nada de push directo

```bash
curl -fsS -X POST "http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/branch_protections" \
  -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d '{"branch_name":"main","enable_push":false,"enable_pull_request":true,"require_approvals":0}'
```

Ahora probá que falla:

```bash
echo 'sin proteger' >> README.md
git commit -am "chore: intento de push directo"
git push origin main
# remote: Not allowed to push to protected branch main
# ! [remote rejected] main -> main (pre-receive hook declined)
git reset --hard origin/main        # deshacemos el intento descartado
```

El hook `pre-receive` rechaza el push **antes** de que entre: no hay nada que
limpiar del lado del servidor.

La misma regla se puede aplicar por API cuando querés programarla:

```bash
POST /repos/<o>/<r>/branch_protections   {branch_name, enable_push:false, enable_pull_request:true, require_approvals:0}
GET  /repos/<o>/<r>/branch_protections   # leer
```

## 4. Rama, Pull Request y merge

```bash
git switch -c feature/resta
# agregá def restar(a, b): return a - b  en app.py
git commit -am "feat: agrega restar"
git push -u origin feature/resta

curl -fsS -X POST "http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/pulls" \
  -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d '{"title":"feat: agrega restar","head":"feature/resta","base":"main"}'

# mergear el PR (el cuerpo es Do:"merge")
curl -sS -X POST "http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/pulls/<n>/merge" \
  -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d '{"Do":"merge","merge_message":"Merge branch feature/resta"}'
```

Dos detalles de la API que cuestan horas si no los sabés:

- **Gitea responde `200` con cuerpo vacío** cuando el merge sale bien: validá
  por código HTTP o por `GET /pulls/<n>` (`"merged": true`), no asumiendo JSON.
- Si el PR ya estaba mergeado, el mismo endpoint devuelve **`405`**
  `{"message":"The PR is already merged"}`: el merge es idempotente.

Cerrar el ciclo en el clone:

```bash
git fetch origin && git switch main && git pull --ff-only
git log --oneline --graph -n 6     # el merge de PR quedó en main
grep -q "def restar" app.py
```

## 5. El run posterior y el historial

Cada push y cada merge de PR genera otro run; `concurrency` con
`cancel-in-progress` puede **cancelar** un run anterior de la misma rama
(`conclusion: cancelled`), lo cual es normal. Lo que no puede haber es un
`failure`.

```bash
git log --oneline --graph --all -n 8
git status -sb
```

---

## Verificaciones

| # | Qué comprueba | Cómo lo hace |
|---|---|---|
| 1 | `healthz` en verde | `curl /api/healthz` |
| 2 | Runner online | `GET /admin/actions/runners` con `status=online` |
| 3 | `main` tiene protección | `GET /branch_protections` con `enable_push=false` |
| 4–5 | El push directo fue rechazado y no dejó commit | `git log origin/main..main` sin ese mensaje |
| 6–8 | Existe el PR, está mergeado y `restar` llegó a `main` | `GET /pulls`, `"merged":true`, `grep "def restar"` |
| 9 | Al menos 2 runs de CI | `GET /actions/runs` |
| 10 | **Ningún run falló** y hay éxitos | `conclusion` sin `failure` y algún `success` |
| 11 | `feature/resta` es ancesto de `main` | `git merge-base --is-ancestor` |
| 12 | `main` tiene upstream | `git branch -vv` |
| 13–14 | Working tree limpio y sin marcadores de conflicto | `--porcelain` + `grep` |
| 15–16 | El repo existe y reporta `has_actions` | `GET /repos/…` |
| 17 | askpass con permisos `700` | `stat -c %a` |

---

## Errores frecuentes

1. **`run` en `failure` con `could not read Username for 'http://gitea:3000'`.**
   El `builtin:checkout` no pudo inyectar credenciales: casi siempre es la
   imagen del job (labels del runner). Con `git < 2.31` el checkout no puede
   autenticar el clone de un repo privado. Mantené la imagen oficial del
   runner (`docker.gitea.com/runner-images:ubuntu-latest`) y los labels de
   `compose.yaml`.
2. **`runner` en `idle` y los runs quedan `queued`.** Levantá el stack:
   `bash 04/scripts/00_setup_gitea_local.sh` (es idempotente).
3. **`405 The PR is already merged`.** No es un error: el merge ya estaba
   hecho. Contálo como éxito (idempotencia).
4. **Parsear la respuesta del merge con `json.load`.** Si el cuerpo viene
   vacío, Python revienta. Usá `-w '%{http_code}'` o leé el estado del PR.
5. **`Not allowed to push to protected branch main` cuando no esperabas.**
   La protección que creaste en este ejercicio sigue activa para todos los
   laboratorios siguientes: publicá siempre por rama + PR.
6. **Pegar el token en un comando.** Queda en el historial del shell; usá
   cabeceras con variables del runtime y `chmod 700` en el askpass.

---

## Limpieza

```bash
bash 01/cleanup/06_integracion_pr_proteccion_y_actions.cleanup.sh
# para además borrar el repo taskflow/mi-app-gitea-ci en Gitea:
CLEANUP_GITEA_LIVE=1 bash 01/cleanup/06_integracion_pr_proteccion_y_actions.cleanup.sh
```

Por defecto borra sólo `/tmp/lab-git-06-integracion` y **conserva** el stack,
el runner y el repo en Gitea.
