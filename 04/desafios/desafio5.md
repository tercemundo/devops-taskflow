MÓDULO 04 · GITEA ACTIONS / CI-CD

Gitea API + gt, workflow_dispatch, vars y
secrets
Desafío · 05_lab_gh_cli_workflows_secretos_y_variables

Objetivo
Resolver el ejercicio Gitea API + gt, workflow_dispatch, vars y secrets del módulo 04. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-cicd-ghcli

Consigna
1. Revisá .gitea/workflows/taskflow-gitea-api.yml y sus pruebas estáticas.
2. Estudiá gt auth status/repo list SIEMPRE con --host \"\ $GITEA_LOCAL_URL \".
3. Estudiá curl para API, workflows, runs, variables y secretos ficticios.
4. La respuesta offline valida workflow/comandos; no autentica ni usa red.
5. Live opt-in: crea sólo taskflow-cicd-05, configura TASKFLOW_ENV=lab y
TASKFLOW_DUMMY_SECRET, habilita Actions y observa un run sin abrir logs. Respuesta:
04/soluciones/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh Limpieza:
04/cleanup/05_lab_gh_cli_workflows_secretos_y_variables.cleanup.sh tea es histórica; no se instala
ni se usa. Nunca imprimas tokens/secretos/logs.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Stack local y archivos
El ejercicio está acotado a este stack ya existente:
RecursoValor Gitea desde el host http://localhost:3000 Gitea desde
contenedores http://gitea:3000 API desde el host http://localhost:3000/api/v1 Label de los
jobs gitea:3000 Runner runner5-dind (Gitea Runner 5) Red taskflow-gitea-actions-net
Credenciales runtime /home/devops/devops-taskflow-tools/gitea-runtime/gitea.env Repositorio
live OWNER/taskflow-cicd-05
Generación:
bash 04/scripts/05_lab_gh_cli_workflows_secretos_y_variables.sh
cd /tmp/lab-cicd-ghcli
find . -maxdepth 4 -type f | sort

Archivos principales:
.
├── .actionlint.yml
├── .gitea/workflows/taskflow-gitea-api.yml
├── comandos-gitea-gt-ejemplo.sh
├── tests/test_workflow.sh
├── .gitignore
└── state/
# sólo se completa en modo live

El generador no ejecuta gt , curl , git , Docker ni el runner. state/ y los logs están ignorados
para evitar publicar respuestas, payloads o datos sensibles.

`gt` oficial: host explícito y PAT sin login previo
gitea.env puede definir GITEA_INSTANCE_URL=http://gitea:3000 . Ese nombre es válido dentro de
taskflow-gitea-actions-net , pero no necesariamente en el host. Por eso ningún comando del lab
depende del default: todos llevan --host "$GITEA_LOCAL_URL" y, además, se exporta
GITEA_CLI_HOST con el mismo valor para que la validación del PAT use el host correcto.
set -a
source /home/devops/devops-taskflow-tools/gitea-runtime/gitea.env
set +a
GITEA_LOCAL_URL="${GITEA_LOCAL_URL:-http://localhost:3000}"
export GITEA_CLI_HOST="$GITEA_LOCAL_URL"
# No imprimen el token. auth status se puede redirigir si sólo interesa el código.
gt --host "$GITEA_LOCAL_URL" auth status
gt --host "$GITEA_LOCAL_URL" repo list

No uses env / printenv , set -x , ni pegues el PAT en la URL o en --token . Con GITEA_TOKEN ya
cargado, gt autentica sin guardar el token en el keyring y sin depender de un auth login anterior.
### Comprobación admin opcional del runner
Con un PAT que incluya read:admin :

gt --host "$GITEA_LOCAL_URL" runner list --global

La respuesta live guarda esta salida con permiso 0600 , comprueba que runner5-dind figure online
y no vuelca la tabla completa. No registra, edita ni elimina runners.
### Distinción CLI/API
En este lab gt se emplea para **autenticación, repos y la lectura admin del runner**. Actions,
workflows, runs, variables y secretos se ejercitan con API/curl, sin suponer que la versión
instalada de gt tenga los mismos subcomandos. Para otra versión, gt --host "$GITEA_LOCAL_URL"
<comando> --help documenta su cobertura real; no se inventan equivalencias con gh .
tea sólo se reconoce como la CLI histórica reemplazada por gt ; no se instala ni se ejecuta.

API de Gitea con `curl`
La guía imprimible contiene todos los comandos sin ejecutarlos:
cd /tmp/lab-cicd-ghcli
bash comandos-gitea-gt-ejemplo.sh
bash -n comandos-gitea-gt-ejemplo.sh

Para las llamadas reales se construye el header en memoria:
GITEA_LOCAL_URL="${GITEA_LOCAL_URL:-http://localhost:3000}"
API="${GITEA_LOCAL_URL%/}/api/v1"
AUTH="Authorization: token ${GITEA_TOKEN}"
curl --fail --silent --show-error -H "$AUTH" "$API/user"
curl --fail --silent --show-error -H "$AUTH" \
"$API/repos/OWNER/taskflow-cicd-05"

Reemplazá OWNER por el login devuelto por /user , no por un valor supuesto. No uses curl -v / -trace : podrían revelar el header Authorization .
### Endpoints practicados
OperaciónMétodo y ruta relativa a /api/v1 Identidad GET /user Crear repo POST /user/repos
Habilitar Actions PATCH /repos/OWNER/REPO con has_actions:true Subir workflow PUT
/repos/OWNER/REPO/contents/.gitea/workflows/taskflow-gitea-api.yml Listar workflows GET
/repos/OWNER/REPO/actions/workflows Habilitar workflow PUT
/repos/OWNER/REPO/actions/workflows/WORKFLOW_ID/enable Variables GET/POST
.../actions/variables[/TASKFLOW_ENV] Secretos GET/PUT
.../actions/secrets[/TASKFLOW_DUMMY_SECRET] Dispatch POST
.../actions/workflows/WORKFLOW_ID/dispatches?return_run_details=true Run GET
/repos/OWNER/REPO/actions/runs/RUN_ID Jobs GET /repos/OWNER/REPO/actions/runs/RUN_ID/jobs
TASKFLOW_ENV no es sensible y se puede leer. En la respuesta API su valor puede aparecer en el

campo data (la respuesta tolera también value ). La lista de secretos expone nombres/metadatos,
nunca valores. No hay un GET legítimo para recuperar el contenido de un secreto.
El dispatch usa ref: refs/heads/main y return_run_details=true para obtener workflow_run_id ;
después se verifica ID, display_title , path y evento antes de observar ese run. La solución
consulta estados y jobs, pero no descarga logs.

Workflow manual en `.gitea/workflows`
Gitea descubre el archivo en .gitea/workflows , no en .github/workflows para este ejercicio. Sólo
se ejecuta manualmente:
on:
workflow_dispatch:
inputs:
environment:
required: true
default: lab
type: choice
options: [lab, staging]
version:
required: true
default: 1.0.0-lab
type: string

Los inputs llegan al job por env , no interpolados directamente en scripts:
env:
TASKFLOW_ENV: ${{ vars.TASKFLOW_ENV }}
TASKFLOW_DUMMY_SECRET: ${{ secrets.TASKFLOW_DUMMY_SECRET }}
TASKFLOW_REQUESTED_ENV: ${{ inputs.environment }}
TASKFLOW_VERSION: ${{ inputs.version }}

El job:
selecciona runs-on: ubuntu-latest , el label atendido por runner5-dind ;
tiene timeout-minutes: 5 y permissions: contents: read ;
usa uses: builtin:checkout , integrado en Runner 5 y sin descargar una acción;
valida que la variable y el secreto sean no vacíos;
valida el formato de versión;
imprime entorno y versión, pero sólo informa que el secreto está presente;
simula el despliegue: no despliega infraestructura ni publica paquetes.
El masking del runner es una segunda barrera, no una licencia para imprimir secretos. Tampoco se
usan set -x , env , printenv , toJSON(secrets) ni logs en la respuesta.
Prueba estática:
cd /tmp/lab-cicd-ghcli
bash tests/test_workflow.sh

`GITEA_TOKEN` no siempre significa lo mismo
Hay dos contextos que conviene no confundir:
1. En el shell del host: GITEA_TOKEN es el nombre de la variable que guarda el PAT local leído de
gitea.env . Ese PAT representa al usuario y tiene scopes acotados. GITEA_CLI_HOST y --host
seleccionan la instancia a la que pertenece. 2. Dentro de un job: ${{ secrets.GITEA_TOKEN }} es
el token automático, efímero y limitado que Gitea entrega al job. permissions: reduce sus
permisos. No es el PAT del usuario ni se copia desde gitea.env al workflow.
### Packages requiere PAT

El token automático GITEA_TOKEN no puede publicar en Gitea Packages (por ejemplo, una
imagen OCI). Para publicar packages se necesita un PAT con el scope de escritura de packages
correspondiente, guardado como un secreto Actions separado y con permisos mínimos. Este lab no
crea ese PAT, no configura packages y no publica nada.

Respuesta offline
Desde la raíz del curso:
bash 04/soluciones/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh

La respuesta:
1. genera el escenario si falta; 2. ejecuta checks estáticos y bash -n del generador/guía; 3.
comprueba que todo gt tenga --host y que exista GITEA_CLI_HOST ; 4. valida endpoints de
workflows/runs/variables/secretos en la guía; 5. si gt existe, sólo consulta su ayuda local, sin
autenticación ni red; 6. si actionlint existe, valida el YAML con una excepción estrecha para
builtin:checkout , extensión que actionlint no modela; 7. termina antes de cualquier acceso al
runtime o a Gitea.
No se instala gt , tea , actionlint ni ninguna dependencia.

Práctica live opt-in
### Objetos exactos
La respuesta live crea y registra en state/live-manifest.tsv :
repo privado OWNER/taskflow-cicd-05 , con marca ownership no sensible;
su workflow .gitea/workflows/taskflow-gitea-api.yml (un commit vía Contents API);
variable TASKFLOW_ENV=lab ;
secreto ficticio TASKFLOW_DUMMY_SECRET ;
un solo run workflow_dispatch y su job ya existente en ese repo.
No adopta un repo existente, no sobrescribe variables/secretos, no crea runners, no borra runs y
no toca otros repositorios.
### Ejecución
Revisá previamente que gitea.env tenga permisos restrictivos, un PAT local con permisos para
crear/configurar el repo y read:admin si se usará el preflight de runner. Después:
RUN_GITEA_LIVE=1 \
ALLOW_GITEA_MUTATIONS=1 \
CONFIRM_GITEA_REPOSITORY=taskflow-cicd-05 \
bash 04/soluciones/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh

Orden de la respuesta live:
1. valida las tres guardas y el runtime sin mostrarlo; 2. si gt existe, ejecuta auth status , repo
list y runner list --global , siempre con host local explícito; 3. comprueba /user y que
OWNER/taskflow-cicd-05 no exista; 4. crea el repo privado en main y habilita has_actions ; 5. sube
exactamente el workflow local validado; 6. crea la variable y un valor ficticio único para el secreto,
mediante JSON 0600 ; 7. borra el payload del secreto y limpia el valor en memoria; 8. habilita el

workflow, hace dispatch y registra el ID devuelto; 9. espera completed/success consultando run y
jobs por API.
La carga del archivo es una mutación de contenido del repo nuevo, hecha con Contents API; no
se ejecuta git init/add/commit/push . No hay descargas de acciones ni publicación externa.
### Fallos frecuentes
gitea:3000 no resuelve en el host: faltó --host o GITEA_CLI_HOST ; ese

nombre es para la red de contenedores. En el host usá localhost:3000 .
Run en cola: verificá runner5-dind online y el label gitea:3000 .
Variable/secreto ausente: el workflow falla deliberadamente, sin imprimir el
valor. Revisá nombres y alcance de repo.
HTTP 409 al crear: el objeto ya existe; la respuesta se detiene para no
apropiarse de él. No lo reemplaces manualmente sin verificar propiedad.
Timeout: el run queda registrado en el manifiesto. Consultá su estado por ID;
no despaches otro a ciegas ni vuelques logs sin revisión.

devops-taskflow · módulo 04 · 05_lab_gh_cli_workflows_secretos_y_variables

