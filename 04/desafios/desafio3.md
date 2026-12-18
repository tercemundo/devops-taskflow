MÓDULO 04 · GITEA ACTIONS / CI-CD

03_lab_docker_build_y_push_ghcr
Desafío · 03_lab_docker_build_y_push_ghcr

Objetivo
Resolver el ejercicio 03_lab_docker_build_y_push_ghcr del módulo 04. El script generador deja
el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-cicd-ghcr

Imágenes

python:3.12-alpine

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Alcance y topología local
El stack tiene dos formas de nombrar los servicios:
DesdeGiteaRegistry del lab Navegador/CLI en el host http://localhost:3000 http://127.0.0.1:5000
Jobs en namespace host del runner DinD http://gitea:3000 http://registry:5000
La respuesta live crea, si todavía no existe, este contenedor propio:
nombre: taskflow-cicd-registry ;
imagen open source: registry:2 ;
red existente: taskflow-gitea-actions-net ;
alias de red: registry ;
publicación: 127.0.0.1:5000 → puerto 5000 del contenedor;
etiqueta de propiedad: taskflow.lab=03_lab_docker_build_y_push_ghcr .
No hay autenticación ni TLS porque es un ejercicio aislado. Esto no es una configuración
apta para Internet ni para una red compartida con usuarios no confiables. El puerto se enlaza sólo
a loopback y no se crea un volumen: al eliminar el contenedor propio también desaparece su
almacenamiento de prueba.
La respuesta no crea la red ni modifica Gitea, runner5-dind o el daemon del host. Si falta la red,
falla antes de construir o publicar.

Qué es `registry:2` y qué no es
registry:2 es la imagen de Distribution Registry, una implementación open source del
protocolo Docker Registry HTTP API V2. En este lab se ejecuta como un contenedor independiente.
Guarda manifiestos, capas y tags; no es Docker Hub ni una función automática de Gitea.

DestinoQué esAutenticación/integración habitual Docker Hub ( docker.io )Registry SaaS
multiusuarioCuenta Docker, namespace y access token GHCR ( ghcr.io )GitHub Container
RegistryCuenta GitHub, paquetes y token con permisos de packages Gitea Container
RegistryFunción de paquetes OCI del propio GiteaURL de Gitea, owner y token con alcance de
paquetes registry:2 de este labProceso local independiente en el puerto 5000Ninguna,
deliberadamente, sólo en el escenario aislado
Una referencia como localhost:3000/owner/imagen:tag pertenecería a **Gitea Container
Registry**. Este lab nunca la construye ni la publica. Sus únicas referencias de push/pull son
127.0.0.1:5000/taskflow-cicd-lab:TAG ; el workflow usa el nombre equivalente
registry:5000/taskflow-cicd-lab:TAG dentro de la red.

Build, tag único, push y pull reales
El modo predeterminado no necesita Docker ni credenciales:
bash 04/soluciones/03_lab_docker_build_y_push_ghcr.answers.sh

Sólo verifica estructura, checkout integrado, red, tags, comandos de push/pull, permisos y
ausencia de acciones externas. El ejercicio real requiere opt-in:

RUN_GITEA_LIVE=1 \
bash 04/soluciones/03_lab_docker_build_y_push_ghcr.answers.sh

La respuesta realiza, en orden:
1. Valida python3 , docker , curl , el daemon y la red existente. 2. Rechaza contenedores o
imágenes con los nombres del lab pero sin su guarda de propiedad; nunca reemplaza un objeto
ajeno. 3. Ejecuta python3 -m unittest discover -v . 4. Inicia o reutiliza el registry propio, verifica
alias/puerto y espera /v2/ . 5. Construye taskflow-cicd-registry:local y comprueba usuario no
root y label. 6. Genera lab-YYYYMMDDTHHMMSSZ-PID , sin latest , y crea:
127.0.0.1:5000/taskflow-cicd-lab:lab-...-PID

7. Registra esa referencia en .live-images , hace docker push , inspecciona el manifiesto, elimina
sólo ese tag del daemon y hace docker pull . 8. Consulta _catalog y ejecuta la imagen
recuperada en tf-cicd-registry-smoke , con puerto efímero en loopback. 9. Verifica /healthz y
elimina el contenedor de smoke mediante limpieza con guarda. El registry y las imágenes quedan
para inspección hasta el cleanup.
docker image rm REF antes del pull no borra nada del registry: sólo quita una referencia local. El
siguiente pull consulta el manifiesto remoto; las capas que aún existan localmente pueden
reutilizarse, lo cual es comportamiento normal de Docker y evita copias innecesarias.

El tag incluye fecha y PID para no sobrescribir otro intento. En CI se usa el par
gitea.run_id / gitea.run_attempt , único para cada ejecución e intento.

Workflow de Gitea Actions
Archivo: .gitea/workflows/registry-local.yml .
- name: Checkout integrado, sin acciones externas
uses: builtin:checkout

builtin:checkout lo proporciona el runner y no descarga una acción desde GitHub. El workflow no
contiene actions/checkout , docker/login-action , docker/build-push-action ni otras acciones
externas: los comandos Docker son explícitos.
runs-on: ubuntu-latest
container:
options: --network host
env:
IMAGE_REF: registry:5000/taskflow-cicd-lab:run-${{ gitea.run_id }}-${{ gitea.run_attempt }}

El job presupone que el runner existente runner5-dind ofrece Docker CLI y un daemon DinD
aislado para sus jobs. La red permite resolver registry . El flujo es tests → build → push → quitar
tag local → pull → inspección. Es manual ( workflow_dispatch ), tiene contents: read , timeout y
concurrencia.
Declarar este archivo bajo /tmp no lo publica ni lo ejecuta. Para un run real, el archivo ya
tendría que estar en el repositorio indicado por quien administra el laboratorio; este ejercicio no
hace commits, push ni dispatch.
### HTTP dentro de DinD

Docker suele aceptar HTTP para 127.0.0.1 , pero registry:5000 es otro hostname. El daemon
DinD aislado debe permitir expresamente ese único destino en insecure-registries ; se incluye
dind-daemon.example.json como referencia:
{
"insecure-registries": ["registry:5000"]
}

El archivo es ilustrativo: la respuesta no reinicia daemons ni aplica cambios. No uses esta
excepción en el daemon del host ni como sustituto de TLS fuera del lab. Si el runner ya tiene otra
configuración administrada, conservá su criterio de seguridad y no la sobrescribas con el ejemplo.

Cómo agregar auth y TLS fuera del laboratorio
Antes de exponer un registry real:
1. Publicarlo detrás de HTTPS con certificados válidos y renovación administrada, o configurar
certificado/clave directamente en Distribution. 2. Restringir firewall y red; no publicar 5000
abiertamente. 3. Configurar autenticación htpasswd para un entorno pequeño o un servicio de
tokens para autorización por repositorio/acción ( pull / push ). 4. Guardar certificados, claves y
secretos fuera de imágenes, Dockerfile , workflows y logs; usar permisos mínimos y rotación. 5.
Configurar almacenamiento persistente, backups, políticas de retención y monitoreo. Un
contenedor sin volumen como el del lab no es almacenamiento duradero. 6. En Gitea Container
Registry, usar en cambio su configuración de paquetes y un token dedicado con alcance mínimo.
No reutilizar credenciales de administrador.
insecure-registries desactiva la exigencia normal de HTTPS para un destino y reduce la

protección de confidencialidad/integridad. Su aparición acá está limitada al hostname Docker-inDocker del ejercicio, no es recomendación general.

devops-taskflow · módulo 04 · 03_lab_docker_build_y_push_ghcr

