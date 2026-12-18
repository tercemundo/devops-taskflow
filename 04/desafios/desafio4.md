MÓDULO 04 · GITEA ACTIONS / CI-CD

04_lab_runners_github_hosted_y_self_hosted
Desafío · 04_lab_runners_github_hosted_y_self_hosted

Objetivo
Resolver el ejercicio 04_lab_runners_github_hosted_y_self_hosted del módulo 04. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-cicd-runners

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Equivalencia GitHub-hosted y self-hosted
En GitHub, runs-on: ubuntu-latest selecciona normalmente una VM administrada y efímera. Un
runner self-hosted es infraestructura administrada por quien opera el repositorio/organización:
puede ser una VM, un contenedor o una máquina. La diferencia principal no es el YAML, sino quién
mantiene el worker, cuánto dura su estado y qué acceso tiene a redes, archivos y credenciales.
Gitea Actions adopta gran parte del modelo de jobs/steps/selectores, pero el agente es act_runner
y los labels definen también cómo ejecutar el job:
Selección del workflowLabel del runnerEntorno real ubuntu-latest ubuntulatest:docker://... Contenedor creado por el runner lab-host lab-host:host Entorno donde corre
el proceso runner
Por lo tanto, ubuntu-latest en Gitea no implica una VM hospedada por Gitea. Es sólo el
nombre acordado para un label. En este stack lo ofrece el runner local existente runner5-dind . Del
mismo modo, host significa el entorno del runner: si éste está dentro de un contenedor, no
significa necesariamente la máquina física, aunque sigue siendo un entorno persistente y más
confiable que un job desechable.

Generar y validar sin tocar Gitea
bash 04/scripts/04_lab_runners_github_hosted_y_self_hosted.sh
bash 04/soluciones/04_lab_runners_github_hosted_y_self_hosted.answers.sh

Se generan:
/tmp/lab-cicd-runners/
├── .gitea/workflows/runners-comparativo.yml
├── runner-config.example.yml
└── state/

Los checks verifican:
ubicación .gitea/workflows y trigger manual;
uses: builtin:checkout , sin acciones externas;

selectores ubuntu-latest y [lab-host] ;
diagnóstico runner.name , runner.os y runner.arch , sin secretos, hostname,
workspace, rutas ni volcado del entorno;
dos timeouts, permisos de sólo lectura y concurrencia;
array de labels, capacity: 1 , red compartida, privileged: false y
valid_volumes: [] ;

ausencia de /var/run/docker.sock y de privileged: true en la configuración
efectiva del ejemplo.
Si PyYAML ya está instalado, también parsea ambos documentos y comprueba jobs, selectores,
capacidad y labels. No instala actionlint , act , PyYAML ni ninguna otra herramienta. Un linter

pensado sólo para GitHub no reemplaza la validación contra la versión de Gitea/act_runner
efectivamente desplegada.

Labels, arrays y `capacity`
Fragmento de runner-config.example.yml :
runner:
capacity: 1
labels:
- "ubuntu-latest:docker://docker.gitea.com/runner-images:ubuntu-latest"
- "lab-host:host"

En cada label, el nombre inicial es lo que usa runs-on ; el sufijo :docker://... selecciona una
imagen y :host selecciona ejecución directa en el entorno del runner. El archivo es un fragmento
de referencia: no se aplica y no contiene token de registro.
runs-on: [lab-host]

Un array enumera labels que el runner debe satisfacer en conjunto (AND). No significa “probar
primero uno y después otro” ni configura fallback. Aquí hay un solo elemento para hacer explícita
la sintaxis. Con [linux, lab-host] , un runner que sólo tenga lab-host no tomaría el job. Si ningún
runner online, habilitado, autorizado y compatible está libre, el job queda en cola.
capacity: 1 limita a una tarea concurrente para ese proceso runner. Evita que los dos jobs de este
ejemplo se solapen en el mismo worker. No es una cuota de CPU/RAM, un runner group ni una
garantía de aislamiento. Para más aislamiento hacen falta workers separados y recursos
administrados fuera del YAML.

Red local y checkout integrado
Los jobs de contenedor usan:
container:
options: --network host

La misma red figura en container.network del fragmento del runner. Desde el host se consulta
Gitea como http://localhost:3000 ; desde un job, el nombre DNS es http://gitea:3000 . La
resolución de localhost dentro de un contenedor apuntaría al propio contenedor y no al Gitea del
host.
El workflow usa:
uses: builtin:checkout

Es una acción incorporada en Gitea Runner: no depende de Node.js ni descarga actions/checkout
desde GitHub. El job host no hace checkout porque su objetivo es únicamente imprimir diagnóstico
acotado, no dejar una copia del repositorio en ese entorno.
Crear archivos bajo /tmp no publica el workflow ni produce un run. Para el dispatch opcional,
runners-comparativo.yml ya debe existir en la rama indicada del repositorio. La respuesta no
ejecuta git commit , git push ni escrituras de contenido.

DinD aislado y por qué no montar el socket del host
runner5-dind representa un runner ya provisto con Docker-in-Docker. El daemon DinD debe estar

aislado del daemon Docker del host. Así, imágenes, contenedores, redes y volúmenes creados por
CI pertenecen al entorno del runner y su ciclo de vida puede limpiarse por separado.
No se debe montar:
/var/run/docker.sock del host

El socket no es “sólo un cliente Docker”: permite pedir al daemon del host que cree contenedores,
monte rutas arbitrarias y use privilegios. Un job con acceso puede escapar del aislamiento
esperado, leer o modificar archivos del host, interferir con Gitea/otros runners y apropiarse de
secretos disponibles en esos recursos. Compartir el socket también mezcla la limpieza y los
nombres de objetos de todos los usuarios del daemon.
El DinD del runner puede requerir un contenedor de servicio privilegiado y debe tratarse como
infraestructura confiable. Eso no justifica que cada job sea privileged . En el ejemplo, los jobs
normales tienen privileged: false y no pueden hacer bind mounts arbitrarios.
### Riesgo de lab-host:host y jobs privilegiados
Un job host puede dejar procesos, archivos, cachés o cambios de configuración
que sobrevivan al run.
Puede acceder a redes internas y a cualquier credencial que el entorno del
runner exponga innecesariamente.
privileged: true amplía capacidades/dispositivos y puede facilitar escape o

control del entorno de virtualización/contenedores.
Nunca se debe ejecutar código de forks o contribuciones no revisadas en estos
modos. Hay que usar workers desechables, separados y con secretos mínimos.
El workflow es manual y su diagnóstico no imprime variables, tokens, hostname, rutas, logs de
otros jobs ni información de red.

Validación live del runner existente
La respuesta lee, sólo en modo live:
/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env

El archivo se carga con set +x y salida de credenciales deshabilitada. Se admiten los nombres
usados por el runtime para URL/repositorio y autenticación:
GITEA_URL o GITEA_BASE_URL , obligatoriamente http://localhost:3000 ;
GITEA_REPOSITORY , GITEA_REPO o GITEA_REPO_FULL_NAME como OWNER/REPO ;
GITEA_TOKEN , GITEA_ADMIN_TOKEN o GITEA_ACCESS_TOKEN ; como alternativa,

usuario/contraseña GITEA_USER / GITEA_PASSWORD o GITEA_ADMIN_USER / GITEA_ADMIN_PASSWORD ;

opcionalmente GITEA_RUNNER_NAME , que debe coincidir con runner5-dind .
No se muestran valores ni se copian tokens a argumentos de comandos o archivos de salida. Las
respuestas API se guardan con permisos restrictivos en state/ y sólo se imprimen campos no
secretos del runner esperado.
RUN_GITEA_LIVE=1 \
bash 04/soluciones/04_lab_runners_github_hosted_y_self_hosted.answers.sh

La respuesta intenta primero:
GET /api/v1/admin/actions/runners

Si el token no tiene acceso admin, intenta la lista del repositorio:
GET /api/v1/repos/OWNER/REPO/actions/runners

Después exige exactamente un runner5-dind , estado online , no deshabilitado y labels ubuntulatest + lab-host . busy=true no lo marca offline: significa que está trabajando y otro job podría
quedar en cola. No se consulta un token de registro, no se cambia disabled , no se reinicia el
servicio y no se ejecuta gitea-runner register .

Run diagnóstico opcional
El siguiente opt-in adicional produce una mutación limitada: un solo workflow_dispatch en el
repositorio configurado.
RUN_GITEA_LIVE=1 RUN_GITEA_DIAGNOSTIC=1 \
bash 04/soluciones/04_lab_runners_github_hosted_y_self_hosted.answers.sh

GITEA_REF o GITEA_BRANCH puede seleccionar una rama existente; el valor por defecto es
refs/heads/main . La respuesta:

1. Obtiene por GET los runs previos del workflow. 2. Envía POST .../actions/workflows/runnerscomparativo.yml/dispatches con ref e inputs vacío, sin secretos. 3. Consulta por GET la lista
durante un tiempo acotado hasta identificar un run nuevo. 4. Imprime únicamente ID, estado y
conclusión; no obtiene logs ni variables.
Puede fallar si el workflow todavía no está en esa rama, Actions está deshabilitado, el token no
puede despachar o ningún runner compatible toma los jobs. La respuesta no publica el archivo ni
repara esa configuración. Antes de habilitar el dispatch hay que aceptar que se ejecutará también
el job lab-host .

Cleanup local
bash 04/cleanup/04_lab_runners_github_hosted_y_self_hosted.cleanup.sh

Sólo elimina /tmp/lab-cicd-runners , incluidas las respuestas JSON locales, si el directorio conserva
la marca exacta de propiedad. No lee gitea.env , no ejecuta Docker ni API y no toca:
runner5-dind , su registro, estado o configuración;

workflows o contenido del repositorio;
runs despachados, que tampoco se cancelan ni borran;

Gitea, su red, registry, imágenes, contenedores u otros labs.

devops-taskflow · módulo 04 · 04_lab_runners_github_hosted_y_self_hosted

