# Solución — `01_lab_ci_gitea_actions.sh`

**Script generador:** `scripts/10_app_integrador/01_lab_ci_gitea_actions.sh`
**Escenario creado en:** `/tmp/lab-app-ci`
**Tema:** integrar el **monorepo** TaskFlow (backend, audit-worker, frontend) en
un pipeline de **CI con Gitea Actions**: un job por servicio, tests reales y
build del frontend.

> **Alcance.** El generador crea un repo git independiente con una copia de
> `app/` y un workflow `.gitea/workflows/ci.yml`. No toca el clúster ni Gitea:
> el push y el run real son opt-in (`RUN_GITEA_LIVE=1`).
> Cleanup con `APP_CLEANUP_CONFIRM=/tmp/lab-app-ci`.

---

## 1. Qué se integra: el monorepo

El proyecto final no es un script suelto: son **tres servicios** que se
construyen y despliegan juntos. La primera pregunta de cualquier CI es *qué se
prueba y en qué orden*.

```text
app/
├── backend-api/     FastAPI + SQLAlchemy + MariaDB   → pytest
├── audit-worker/    FastAPI (microservicio de eventos) → pytest
└── frontend/        React + Vite                      → npm run build
```

Cada servicio tiene su propio `requirements.txt`/`package.json`. Por eso el CI
**no** corre un único comando global: corre **un job por servicio**, en
paralelo, cada uno con su `working-directory`.

> **Por qué jobs separados y no uno solo.** Si el build del frontend rompe, no
> tiene por qué bloquear el resultado de los tests de Python. Jobs separados dan
> señal granular: el fallo dice *qué* servicio rompió, y los que pasan quedan
> verdes aunque otro falle.

---

## 2. El workflow: estructura

```yaml
name: taskflow-ci

on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read            # el CI sólo lee: principio de mínimo privilegio

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true  # un push nuevo cancela el run viejo de la misma rama

jobs:
  backend:   # app/backend-api  → pytest
  audit:     # app/audit-worker → pytest
  frontend:  # app/frontend     → npm run build
```

| Clave | Para qué |
|---|---|
| `on: [push, pull_request, workflow_dispatch]` | Se dispara al empujar, en PR y a mano |
| `permissions.contents: read` | El token del job no puede escribir el repo |
| `concurrency.cancel-in-progress` | Evita que runs viejos pisen al nuevo |
| `timeout-minutes` | Un job colgado no consume el runner para siempre |

> **`cancel-in-progress` no es cosmético.** Sin él, dos pushes seguidos dejan dos
> runs compitiendo; el viejo puede terminar *después* del nuevo y dejar un
> estado engañoso. Con él, sólo corre el último commit de la rama.

---

## 3. Los tests no son de mentira

El CI corre los **mismos** tests que corrés a mano. En el backend, la suite usa
**SQLite en memoria** en lugar de MariaDB:

```python
# app/backend-api/tests/conftest.py
engine = create_engine("sqlite://", connect_args={"check_same_thread": False},
                       poolclass=StaticPool)
app_module.app.dependency_overrides[app_module.get_db] = override_get_db
```

```text
backend-api: 9 passed
audit-worker: 5 passed
```

> **Por qué SQLite y no MariaDB en CI.** Un test unitario no debe necesitar un
> servidor de base de datos: eso lo vuelve lento y frágil. La integración real
> con MariaDB se prueba en el **lab 03** (despliegue en Kubernetes). El CI
> valida lógica; el clúster valida integración.

---

## 4. Un bug que sólo aparece en el CI real

Al correr el pipeline **de verdad** (no el modo local), el job de
`audit-worker` falló:

```text
.venv/bin/python: No module named pytest
```

El `requirements.txt` del audit-worker **no declaraba** `pytest` ni `httpx` (que
`TestClient` necesita). En local no se notaba porque el venv compartido ya las
tenía instaladas de antes.

```diff
 # app/audit-worker/requirements.txt
 fastapi==0.115.0
 uvicorn[standard]==0.30.6
+pytest==8.3.3
+httpx==0.27.2
```

> **La lección.** Un CI que instala dependencias desde `requirements.txt` es la
> única forma de detectar que faltaba declarar una. Si el pipeline "pasa" sólo
> porque tu máquina ya tenía algo instalado, no está probando nada. Después del
> fix, el run real terminó en `success`.

---

## 5. Correr el CI de verdad (modo LIVE)

```bash
RUN_GITEA_LIVE=1 bash soluciones/10_app_integrador/01_lab_ci_gitea_actions.answers.sh
```

Qué hace el modo live, sin mostrar jamás el token:

1. Carga `gitea-runtime/gitea.env` con `set -a` (las variables no se imprimen).
2. Crea/reutiliza el repo privado `taskflow/taskflow-cicd-10-ci`.
3. Habilita Actions (`PATCH {"has_actions": true}`).
4. Hace push con un **`GIT_ASKPASS` efímero**: la credencial nunca queda en
   `.git/config` ni en la línea de comandos.
5. Consulta `actions/runs` y espera a que el run del commit termine.

```text
  el repo taskflow-cicd-10-ci ya existe; se reutiliza
  el historial remoto diverge; se reescribe el repo del lab
    OK: push realizado; commit b3aa8cfd6875
  run 10: queued; esperando...
  run 10: in_progress; esperando...
    OK: run 10 success (http://localhost:3000/taskflow/taskflow-cicd-10-ci/actions/runs/10)
```

> **Re-ejecutable sin `--force` ciego.** Si el remoto ya tiene commits de una
> corrida anterior, primero intenta `git rebase origin/main`. Sólo si diverge de
> verdad reescribe el repo **del lab** con `--force-with-lease`, que aborta si
> alguien más empujó entre medio. El repo real del curso nunca se toca.

---

## 6. Por qué `actionlint` avisa (y por qué no importa)

`actionlint` es de GitHub. Gitea extiende la sintaxis con dos cosas que aquél no
conoce:

| Aviso de actionlint | Por qué es falso positivo |
|---|---|
| `undefined variable "gitea"` | Gitea expone `gitea.*` (`workflow`, `ref`, `run_id`...) |
| `builtin:checkout` formato inválido | `builtin:checkout` es la acción nativa de Gitea |

El `answers.sh` filtra **sólo** esos dos patrones y falla ante cualquier otro
error real de sintaxis.

---

## 7. Verificaciones del `answers.sh` (modo local, sin red)

| # | Verificación |
|---|---|
| 1 | Escenario y marca de propiedad correctos |
| 2 | `pytest` real: backend **9 passed**, audit **5 passed** |
| 3 | Frontend compila (`dist/index.html` existe) |
| 4 | Workflow: 3 jobs, `working-directory` por servicio, `pytest` en ambos |
| 5 | Sin `printenv`, `set -x` ni `secrets.*` en el workflow |
| 6 | `cancel-in-progress: true` presente |
| 7 | `actionlint` sin errores reales (ignora avisos de Gitea) |

```text
RESULTADO: todas las verificaciones OK
```

---

## 8. Limpieza

```bash
# sólo lista lo que haría
bash cleanup/10_app_integrador/01_lab_ci_gitea_actions.cleanup.sh

# borra el escenario local
APP_CLEANUP_CONFIRM=/tmp/lab-app-ci \
  bash cleanup/10_app_integrador/01_lab_ci_gitea_actions.cleanup.sh

# además borra el repo remoto del lab en Gitea
APP_CLEANUP_CONFIRM=/tmp/lab-app-ci APP_CLEANUP_REMOTE=1 \
  bash cleanup/10_app_integrador/01_lab_ci_gitea_actions.cleanup.sh
```

- Verifica la marca `.taskflow-lab-owner` antes de borrar: si el directorio es
  de otro lab, **se niega**.
- El borrado remoto es **opt-in** y sólo toca `taskflow-cicd-10-ci`.
- Nunca toca otros repos de Gitea ni el repo real del curso.

---

## 9. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `No module named pytest` en el job | Falta la dep en `requirements.txt` | Declararla (fue un bug real de este lab) |
| El run queda `queued` para siempre | El runner no está online | Revisar `taskflow-gitea-runner` (módulo 06) |
| `git push` → `Unauthorized` | `GIT_ASKPASS` sin las variables cargadas | Cargar `gitea.env` con `set -a` |
| `Updates were rejected` al re-ejecutar | El remoto tiene commits previos | El script ya hace rebase/force-with-lease |
| `actionlint` marca `builtin:checkout` | Es de GitHub, no conoce Gitea | Falso positivo: se ignora |
| El job de frontend "pasa" sin compilar | `npm` no está y el job hace `exit 0` | Instalar Node en el runner o revisar el aviso |

---

## 10. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| Runner local `ubuntu-latest` | Runners efímeros autohospedados con caché |
| `python3 -m venv` por job | Imagen de CI pinneada con las deps |
| Sin caché de pip/npm | Caché de dependencias entre runs |
| `push` a un repo local | Protección de rama + required checks antes de merge |
| Frontend con `exit 0` si falta npm | Job que falla si el entorno no puede compilar |
| Tests con SQLite | Suite de integración contra MariaDB real en un job aparte |
