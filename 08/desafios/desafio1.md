MÓDULO 08 · PROYECTO INTEGRADOR

01_lab_ci_gitea_actions
Desafío · 01_lab_ci_gitea_actions

Objetivo
Resolver el ejercicio 01_lab_ci_gitea_actions del módulo 08. El script generador deja el escenario
armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-app-ci

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Qué se integra: el monorepo
El proyecto final no es un script suelto: son tres servicios que se construyen y despliegan juntos.
La primera pregunta de cualquier CI es *qué se prueba y en qué orden*.
app/
├── backend-api/
├── audit-worker/
└── frontend/

FastAPI + SQLAlchemy + MariaDB
→ pytest
FastAPI (microservicio de eventos) → pytest
React + Vite
→ npm run build

Cada servicio tiene su propio requirements.txt / package.json . Por eso el CI no corre un único
comando global: corre un job por servicio, en paralelo, cada uno con su working-directory .
Por qué jobs separados y no uno solo. Si el build del frontend rompe, no
tiene por qué bloquear el resultado de los tests de Python. Jobs separados dan
señal granular: el fallo dice *qué* servicio rompió, y los que pasan quedan
verdes aunque otro falle.

El workflow: estructura
name: taskflow-ci
on:
push:
pull_request:
workflow_dispatch:
permissions:
contents: read

# el CI sólo lee: principio de mínimo privilegio

concurrency:
group: ${{ gitea.workflow }}-${{ gitea.ref }}
cancel-in-progress: true # un push nuevo cancela el run viejo de la misma rama
jobs:
backend:
audit:
frontend:

# app/backend-api → pytest
# app/audit-worker → pytest
# app/frontend
→ npm run build

ClavePara qué on: [push, pull_request, workflow_dispatch] Se dispara al empujar, en PR y a
mano permissions.contents: read El token del job no puede escribir el repo concurrency.cancel-inprogress Evita que runs viejos pisen al nuevo timeout-minutes Un job colgado no consume el runner
para siempre
cancel-in-progress no es cosmético. Sin él, dos pushes seguidos dejan dos

runs compitiendo; el viejo puede terminar *después* del nuevo y dejar un
estado engañoso. Con él, sólo corre el último commit de la rama.

Los tests no son de mentira
El CI corre los mismos tests que corrés a mano. En el backend, la suite usa SQLite en memoria
en lugar de MariaDB:
# app/backend-api/tests/conftest.py
engine = create_engine("sqlite://", connect_args={"check_same_thread": False},
poolclass=StaticPool)
app_module.app.dependency_overrides[app_module.get_db] = override_get_db

backend-api: 9 passed
audit-worker: 5 passed

Por qué SQLite y no MariaDB en CI. Un test unitario no debe necesitar un
servidor de base de datos: eso lo vuelve lento y frágil. La integración real
con MariaDB se prueba en el lab 03 (despliegue en Kubernetes). El CI
valida lógica; el clúster valida integración.

Un bug que sólo aparece en el CI real
Al correr el pipeline de verdad (no el modo local), el job de audit-worker falló:
.venv/bin/python: No module named pytest

El requirements.txt del audit-worker no declaraba pytest ni httpx (que TestClient necesita).
En local no se notaba porque el venv compartido ya las tenía instaladas de antes.
# app/audit-worker/requirements.txt
fastapi==0.115.0
uvicorn[standard]==0.30.6
+pytest==8.3.3
+httpx==0.27.2

La lección. Un CI que instala dependencias desde requirements.txt es la
única forma de detectar que faltaba declarar una. Si el pipeline "pasa" sólo
porque tu máquina ya tenía algo instalado, no está probando nada. Después del
fix, el run real terminó en success .

Correr el CI de verdad (modo LIVE)
RUN_GITEA_LIVE=1 bash 08/soluciones/01_lab_ci_gitea_actions.answers.sh

Qué hace el modo live, sin mostrar jamás el token:
1. Carga gitea-runtime/gitea.env con set -a (las variables no se imprimen). 2. Crea/reutiliza el
repo privado taskflow/taskflow-cicd-10-ci . 3. Habilita Actions ( PATCH {"has_actions": true} ). 4.

Hace push con un GIT_ASKPASS efímero: la credencial nunca queda en .git/config ni en la línea
de comandos. 5. Consulta actions/runs y espera a que el run del commit termine.
el repo taskflow-cicd-10-ci ya existe; se reutiliza
el historial remoto diverge; se reescribe el repo del lab
OK: push realizado; commit b3aa8cfd6875
run 10: queued; esperando...
run 10: in_progress; esperando...
OK: run 10 success (http://localhost:3000/taskflow/taskflow-cicd-10-ci/actions/runs/10)

Re-ejecutable sin --force ciego. Si el remoto ya tiene commits de una
corrida anterior, primero intenta git rebase origin/main . Sólo si diverge de
verdad reescribe el repo del lab con --force-with-lease , que aborta si
alguien más empujó entre medio. El repo real del curso nunca se toca.

Por qué `actionlint` avisa (y por qué no importa)
actionlint es de GitHub. Gitea extiende la sintaxis con dos cosas que aquél no conoce:

Aviso de actionlintPor qué es falso positivo undefined variable "gitea" Gitea expone gitea.*
( workflow , ref , run_id ...) builtin:checkout formato inválido builtin:checkout es la acción nativa
de Gitea
El answers.sh filtra sólo esos dos patrones y falla ante cualquier otro error real de sintaxis.

Verificaciones del `answers.sh` (modo local, sin red)
#Verificación 1Escenario y marca de propiedad correctos 2 pytest real: backend 9 passed, audit 5
passed 3Frontend compila ( dist/index.html existe) 4Workflow: 3 jobs, working-directory por
servicio, pytest en ambos 5Sin printenv , set -x ni secrets.* en el workflow 6 cancel-inprogress: true presente 7 actionlint sin errores reales (ignora avisos de Gitea)
RESULTADO: todas las verificaciones OK

Errores comunes
SíntomaCausaSolución No module named pytest en el jobFalta la dep en
requirements.txt Declararla (fue un bug real de este lab) El run queda queued para siempreEl
runner no está onlineRevisar taskflow-gitea-runner (módulo 04) git push →
Unauthorized GIT_ASKPASS sin las variables cargadasCargar gitea.env con set -a Updates were
rejected al re-ejecutarEl remoto tiene commits previosEl script ya hace rebase/force-with-lease
actionlint marca builtin:checkout Es de GitHub, no conoce GiteaFalso positivo: se ignora El job
de frontend "pasa" sin compilar npm no está y el job hace exit 0 Instalar Node en el runner o
revisar el aviso

Para producción (lo que el lab **no** hace)
LabProducción Runner local ubuntu-latest Runners efímeros autohospedados con caché python3 m venv por jobImagen de CI pinneada con las deps Sin caché de pip/npmCaché de dependencias
entre runs push a un repo localProtección de rama + required checks antes de merge Frontend
con exit 0 si falta npmJob que falla si el entorno no puede compilar Tests con SQLiteSuite de
integración contra MariaDB real en un job aparte

devops-taskflow · módulo 08 · 01_lab_ci_gitea_actions

