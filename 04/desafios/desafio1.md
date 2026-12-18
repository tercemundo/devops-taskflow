MÓDULO 04 · GITEA ACTIONS / CI-CD

01_lab_ci_basico_workflows_y_tests
Desafío · 01_lab_ci_basico_workflows_y_tests

Objetivo
Resolver el ejercicio 01_lab_ci_basico_workflows_y_tests del módulo 04. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-cicd-basico

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Convenciones del stack local
Gitea 28.x, disponible desde el host en http://localhost:3000 .
Los jobs usan http://gitea:3000 como URL interna.
Runner gitea/runner:5-dind , con Docker aislado, en la red
taskflow-gitea-actions-net .

El label del job es ubuntu-latest ; debe existir un runner registrado con ese
label y con python3 disponible para este workflow.
Los workflows viven en .gitea/workflows/ .
Se usa exclusivamente uses: builtin:checkout : no se descargan acciones
externas ni se depende de otro servicio CI.
El runtime secreto está fuera del repositorio, en:
/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env

Contiene GITEA_ADMIN_USER , GITEA_ADMIN_PASSWORD , GITEA_TOKEN (PAT local), GITEA_LOCAL_URL ,
GITEA_INSTANCE_URL , GITEA_REGISTRY_HOST=localhost:3000 , GITEA_REGISTRY_INTERNAL=gitea:3000 y
GITEA_REPO_OWNER=taskflow . El modo local no lee ese archivo. El modo live exige que exista y valida
las convenciones sin mostrar ninguno de sus valores.

Generar y recorrer el escenario
bash 04/scripts/01_lab_ci_basico_workflows_y_tests.sh
cd /tmp/lab-cicd-basico
find . -maxdepth 4 -type f | sort

Archivos principales:
.
├── .gitea/workflows/ci.yml
├── taskflow.py
├── tests/
│
├── __init__.py
│
└── test_taskflow.py
└── .gitignore

TaskManager normaliza títulos, evita duplicados, completa tareas y devuelve copias de su estado.
Las seis pruebas comprueban resultados y errores reales; no hay dependencias que instalar.

El generador tiene una ruta fija y una marca .taskflow-lab-owner . Si el directorio existe sin esa
guarda, se detiene en vez de sobrescribirlo.

Ejecutar los tests antes de mirar CI
cd /tmp/lab-cicd-basico
python3 -m unittest discover -v

python3 -m unittest usa el runner incluido en Python, sin pip .
discover busca módulos test*.py .
-v identifica cada prueba.
tests/__init__.py permite recorrer el directorio como paquete desde la raíz.

También se puede ejecutar una prueba puntual:
python3 -m unittest \
tests.test_taskflow.TaskManagerTests.test_complete_marca_la_tarea -v

Una salida exitosa termina con OK . Una falla devuelve un código distinto de cero y, con el mismo
comando en CI, hace fallar el step y el job.

Anatomía de `.gitea/workflows/ci.yml`
### Workflow y triggers
Gitea descubre el YAML por su ubicación .gitea/workflows/ . Declara los tres eventos soportados
que usa el lab:
on:
push:
pull_request:
workflow_dispatch:

push : ejecuta CI al recibir commits.
pull_request : valida una propuesta antes de integrarla.
workflow_dispatch : permite iniciarla manualmente desde Actions; Gitea lo

ofrece para workflows disponibles en la rama predeterminada.
Declarar estos eventos en /tmp no crea runs. El modo live genera un push real; los otros triggers
quedan listos para practicar después.
### Permisos, concurrencia y timeout
permissions:
contents: read
concurrency:
group: ${{ gitea.workflow }}-${{ gitea.ref }}
cancel-in-progress: true

El workflow sólo necesita leer el contenido. Gitea conserva el contexto github por compatibilidad
con la sintaxis de Actions; no implica conectarse a GitHub. El grupo combina workflow y ref: un
push nuevo puede cancelar el run anterior de esa rama sin cancelar otras ramas. timeout-minutes:
10 acota un job colgado.
### Runner, job y steps

jobs:
tests:
runs-on: ubuntu-latest
timeout-minutes: 10
steps:
- uses: builtin:checkout
# ...

El job tests agrupa pasos que comparten workspace. runs-on selecciona el runner local
registrado con ubuntu-latest , no una VM pública. builtin:checkout materializa el commit sin
descargar una acción externa.
El step principal usa Bash estricto:
- name: Ejecutar pruebas y conservar el reporte del workspace
shell: bash
run: |
set -euo pipefail
python3 -m unittest discover -v 2>&1 | tee test-results.txt

tee muestra y guarda el reporte en el workspace del job. pipefail evita que el éxito de tee
oculte una falla de los tests. El archivo no se publica como artefacto: hacerlo requeriría otra
funcionalidad y no es necesario para el objetivo de este lab.

Respuesta ejecutable local
Desde la raíz del curso:
bash 04/soluciones/01_lab_ci_basico_workflows_y_tests.answers.sh

Requisitos: python3 ; actionlint es opcional y nunca se instala automáticamente. La respuesta:
1. Genera el escenario si falta y comprueba su guarda. 2. Ejecuta los seis tests y guarda testresults.txt . 3. Verifica triggers, permisos de lectura, ausencia de escritura, runner, timeout,
concurrencia, builtin:checkout y el comando de tests. 4. Rechaza cualquier uses adicional o
dependencia de acciones externas. 5. Ejecuta actionlint si está disponible. 6. No lee gitea.env ,
no ejecuta Git y no usa la red mientras RUN_GITEA_LIVE=0 .
### Ajuste de actionlint para sintaxis Gitea
actionlint no reconoce de forma nativa el esquema builtin: de Gitea. Para conservar sus demás
comprobaciones, la respuesta crea una copia temporal del YAML y reemplaza sólo en esa copia
builtin:checkout por una referencia con sintaxis reconocible. Ejecuta actionlint sobre la copia y
la elimina.

El workflow original nunca se modifica ni se ejecuta esa referencia sustituta; no hay descarga de
acciones. Si falta actionlint , se informa la omisión y los checks estructurales siguen siendo
válidos. Para exigirlo:
REQUIRE_ACTIONLINT=1 \
bash 04/soluciones/01_lab_ci_basico_workflows_y_tests.answers.sh

Modo live opcional: push y run real en Gitea local
Esta sección modifica el Gitea local. Requiere el stack y un runner

ubuntu-latest activos. No publica en servicios externos.
RUN_GITEA_LIVE=1 \
bash 04/soluciones/01_lab_ci_basico_workflows_y_tests.answers.sh

Antes de cualquier conexión, la respuesta exige el archivo de runtime y todas sus variables. Si
falta, falla con un mensaje claro; esto no afecta al modo offline. Después:
1. Comprueba por API que Gitea informe una versión 28.x . 2. Crea el repositorio privado
taskflow/taskflow-cicd-01 si no existe; admite owner de organización o el usuario autenticado por
el PAT. 3. Habilita Actions con has_actions mediante API. 4. Inicializa Git sólo dentro de WORK_DIR ,
configura autoría local y prepara main . No fuerza push ni pisa un repositorio con historial
desconocido. 5. Hace commit y push a http://localhost:3000/taskflow/taskflow-cicd-01.git . La
URL no contiene credenciales: un GIT_ASKPASS local toma usuario y PAT del entorno sin escribirlos
en .git/config ni en argumentos. 6. Consulta /api/v1/repos/taskflow/taskflow-cicd01/actions/runs hasta encontrar el head_sha del commit. Espera como máximo 180 segundos y
exige status=completed y conclusion=success .
El PAT se agrega a headers en memoria mediante Python stdlib. Los errores API no imprimen
cuerpos de respuesta, tokens ni contraseñas. Si el run no aparece o falla, se informa el problema
para revisar el runner; no se simula un éxito.
En ejecuciones posteriores con el mismo WORK_DIR , un commit vacío permite volver a disparar CI.
Si el directorio fue regenerado pero el repo remoto ya tiene contenido, la respuesta se detiene en
vez de forzar la historia.

devops-taskflow · módulo 04 · 01_lab_ci_basico_workflows_y_tests

