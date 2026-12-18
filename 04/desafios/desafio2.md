MÓDULO 04 · GITEA ACTIONS / CI-CD

02_lab_docker_build_y_push_dockerhub
Desafío · 02_lab_docker_build_y_push_dockerhub

Objetivo
Resolver el ejercicio 02_lab_docker_build_y_push_dockerhub del módulo 04. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-cicd-dockerhub

Imágenes

python:3.12-alpine

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Stack y nombres del registry
Gitea 28.x y runner gitea/runner:5-dind con Docker aislado.
Red taskflow-gitea-actions-net y label ubuntu-latest .
Workflow en .gitea/workflows/container.yml .
Checkout exclusivamente con uses: builtin:checkout ; build, login y push se
hacen con Docker CLI directo, sin acciones Docker externas.
La misma imagen cambia de host según desde dónde se resuelva:
ContextoRegistryReferencia del repositorio Host / respuesta
live localhost:3000 localhost:3000/taskflow/taskflow-cicd-lab:TAG Job en la red del
runner gitea:3000 gitea:3000/taskflow/taskflow-cicd-lab:TAG
El runtime secreto está fuera del repo en /home/devops/devops-taskflow-tools/gitearuntime/gitea.env . Incluye usuario y contraseña de administración, GITEA_TOKEN (PAT local), ambas
URLs, ambos hosts de registry y GITEA_REPO_OWNER=taskflow . El modo local no lo lee; el live lo exige
y valida sin imprimir valores.

Tests unitarios y Dockerfile seguro
cd /tmp/lab-cicd-dockerhub
python3 -m unittest discover -v

El Dockerfile usa una sola etapa porque no hay dependencias que compilar:
FROM python:3.12-alpine
RUN addgroup -S -g 10001 app \
&& adduser -S -D -H -u 10001 -G app app
WORKDIR /app
COPY --chown=10001:10001 app.py ./
USER 10001:10001
EXPOSE 8000
CMD ["python", "app.py"]

La base Alpine reduce archivos innecesarios.
COPY incluye únicamente app.py , no secretos ni todo el directorio.
USER 10001:10001 evita ejecutar como root.
ENV desactiva bytecode y mantiene logs sin buffer.
EXPOSE documenta el puerto, pero no lo publica.
.dockerignore excluye Git, workflows, tests, auth aislada y registros live.

La etiqueta taskflow.lab permite que answers y cleanup reconozcan sus propios
recursos; no contiene credenciales.

Build, tag y smoke test local
### docker build

docker build --tag taskflow-cicd-dockerhub:local .
docker image inspect taskflow-cicd-dockerhub:local --format '{{.Config.User}}'
# Esperado: 10001:10001

El último . es el contexto de build. Construir sólo deja capas y una referencia en el daemon: no
publica nada. La respuesta comprueba además el usuario de la imagen.
### Smoke test real
Un build exitoso no demuestra que la aplicación funcione. La respuesta inicia tf-cicd-dockerhubsmoke con la etiqueta del lab y ejecuta dentro de ese mismo contenedor una consulta Python a
http://127.0.0.1:8000/healthz . Exige HTTP 200 y el JSON exacto durante un máximo acotado de
reintentos.
No publica puertos en el host: docker exec entra a la red del contenedor y el mismo mecanismo
funciona con el Docker aislado del runner. Un trap elimina el contenedor propio incluso si el
smoke falla; nunca reemplaza un contenedor sin la etiqueta del lab.
### docker tag y docker push
Una imagen puede tener varias referencias sin duplicar capas. Para Gitea se usa el nombre
totalmente calificado:
localhost:3000/taskflow/taskflow-cicd-lab:lab-YYYYMMDDTHHMMSSZ-PID

docker push IMAGEN:TAG sube ese tag y las capas faltantes. El tag único evita latest y permite
identificar exactamente qué se publicó. El modo local no hace docker tag remoto, login, push ni
pull.

Workflow de Gitea Actions con Docker CLI
Archivo: .gitea/workflows/container.yml .
### Eventos, permisos y concurrencia
Se ejecuta en push , pull_request y workflow_dispatch . Tiene contents: read , timeout de 20
minutos y concurrencia por workflow/ref. El job corre tests, build y smoke en todos los eventos.
El entorno fija las convenciones internas:
env:
REGISTRY: gitea:3000
IMAGE_REPOSITORY: taskflow/taskflow-cicd-lab

Cada paso construye la referencia con $GITEA_SHA , de modo que el tag queda relacionado con el
commit. No se usa latest .
### Build y smoke sin acciones externas
Después de builtin:checkout , el workflow ejecuta python3 -m unittest , docker build --tag y un
contenedor de smoke. El runner gitea/runner:5-dind debe tener su Docker aislado ya configurado;
el YAML no instala Docker, no abre un daemon privilegiado nuevo ni modifica la red taskflowgitea-actions-net .
### Secretos locales para publicar paquetes

En un repositorio Gitea donde se quiera ejecutar este workflow, configurar en Settings → Secrets
and variables → Actions → Secrets:
SecretoContenido REGISTRY_USERNAME Usuario local autorizado sobre taskflow REGISTRY_TOKEN PAT
local con alcance mínimo de escritura/lectura de packages
El YAML contiene referencias ${{ secrets.REGISTRY_USERNAME }} y ${{ secrets.REGISTRY_TOKEN }} ,
nunca valores. **No usa el GITEA_TOKEN automático del job**, porque ese token no está destinado
a publicar packages. El PAT del workflow se llama deliberadamente REGISTRY_TOKEN y debe
configurarse aparte.
El paso de publicación tiene esta condición:
if: >${{
(gitea.event_name == 'push' && gitea.ref == 'refs/heads/main') ||
gitea.event_name == 'workflow_dispatch'
}}

Por tanto, en main o ejecución manual hace login y push; en PR u otras ramas sólo build y smoke.
El token llega por --password-stdin y docker logout se ejecuta mediante trap . No se imprime ni
se incorpora al Dockerfile .

Respuesta ejecutable local sin publicación
bash 04/soluciones/02_lab_docker_build_y_push_dockerhub.answers.sh

Requisitos ya instalados: python3 , docker y acceso al daemon. La respuesta:
1. Genera el escenario si falta y ejecuta los tres tests unitarios. 2. Verifica triggers, runner,
timeout, concurrencia, builtin:checkout , Docker CLI, tag por commit y condiciones de publicación.
3. Rechaza acciones Docker externas, latest , push --all-tags y referencias a tokens
automáticos. 4. Usa DOCKER_CONFIG=/tmp/lab-cicd-dockerhub/.docker-config con permisos 0700 ;
nunca reutiliza ni modifica la auth Docker global. 5. Construye taskflow-cicd-dockerhub:local ,
comprueba USER 10001:10001 y ejecuta el smoke test. 6. Elimina el contenedor y termina sin leer
gitea.env ni consultar Gitea.
La imagen local queda disponible para inspección hasta ejecutar el cleanup.

Modo live opcional: push y pull en Gitea Registry
Esta sección modifica el registry local. Requiere que el PAT local tenga el
alcance de packages necesario. No ejecuta el workflow ni publica fuera del
stack.
RUN_GITEA_LIVE=1 \
bash 04/soluciones/02_lab_docker_build_y_push_dockerhub.answers.sh

Si falta el runtime, falla antes de build, login o push con un mensaje claro; la validación offline
sigue funcionando sin ese archivo. En live, después de los tests, build y smoke:
1. Genera lab-YYYYMMDDTHHMMSSZ-PID y la referencia localhost:3000/taskflow/taskflow-cicdlab:TAG . 2. Registra esa referencia no secreta en .live-images . 3. Hace login con

GITEA_ADMIN_USER y el PAT GITEA_TOKEN mediante stdin. La auth queda sólo en la Docker config

aislada de WORK_DIR . 4. Publica exactamente ese tag, quita sólo su referencia local y ejecuta
docker pull para resolver el manifiesto desde Gitea. 5. Repite el smoke test sobre la imagen
descargada y hace logout. Un trap también intenta logout y limpieza si algo falla.
El artefacto remoto se conserva al terminar. El GITEA_TOKEN del archivo es un PAT para esta
operación del host; no debe confundirse con el token automático GITEA_TOKEN de un job, que el
workflow no utiliza para packages.

Apéndice corto: diferencia con Docker Hub (sin publicación externa)
Docker Hub usaría una referencia como docker.io/USUARIO/IMAGEN:TAG , un usuario y access token
de Docker Hub, y resolución DNS/red hacia ese servicio público. Gitea Registry usa
localhost:3000/taskflow/... desde el host, gitea:3000/taskflow/... desde jobs y un PAT Gitea
con alcance de packages. Los nombres de secretos también son independientes: este lab define
REGISTRY_USERNAME / REGISTRY_TOKEN para Gitea, no credenciales Docker Hub.
Este apéndice es sólo comparativo: el generador, answers y cleanup **no inician sesión, no
consultan ni publican en Docker Hub ni en otro registry externo**.

devops-taskflow · módulo 04 · 02_lab_docker_build_y_push_dockerhub

