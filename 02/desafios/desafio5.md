MÓDULO 02 · DOCKER & COMPOSE

Registro Docker privado local + push/pull de
imagen propia
Desafío · 05_lab_registry_privado_push_pull

Objetivo
Resolver el ejercicio Registro Docker privado local + push/pull de imagen propia del módulo
02. El script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-registry

Imágenes

18080:8000, python:3.12-slim, tf-lab-api:1.0

Consigna
0. No hay daemon corriendo? Verificá con: docker info
1. Levanta un registro privado (imagen oficial registry:2) en el puerto $REGISTRY_PORT : docker
volume create tf-lab-registry-data docker run -d --name tf-lab-registry \\ -p
$REGISTRY_PORT : $REGISTRY_PORT \\ -v tf-lab-registry-data:/var/lib/registry \\ registry:2 # Alternativa
'instalada' en Debian (sin contenedor): sudo apt install docker-registry
2. Verificá la API del registro (debe responder vacío): curl -s
http://localhost: $REGISTRY_PORT /v2/_catalog ; echo # {\"repositories\":[]}
3. Construye la imagen y subila con el prefijo del registro: docker build -t tf-lab-api:1.0 -f
app/Dockerfile app docker tag tf-lab-api:1.0 localhost: $REGISTRY_PORT /tf-lab-api:v1 docker push
localhost: $REGISTRY_PORT /tf-lab-api:v1
4. Consultá el catálogo y las etiquetas: curl -s http://localhost: $REGISTRY_PORT /v2/_catalog ; echo
curl -s http://localhost: $REGISTRY_PORT /v2/tf-lab-api/tags/list ; echo
5. Simulá 'perder' la imagen en local y recuperarla con pull: docker rmi tf-lab-api:1.0
localhost: $REGISTRY_PORT /tf-lab-api:v1 docker images | grep tf-lab-api || echo 'ya no hay rastro
local' docker pull localhost: $REGISTRY_PORT /tf-lab-api:v1 docker run -d --name tf-lab-api-run -p
18080:8000 localhost: $REGISTRY_PORT /tf-lab-api:v1 & curl -s http://localhost:18080/ ; echo #
(puerto 18080 elegido a propósito: 8080/8090/5000 pueden estar en uso en la máquina)
6. Verificá el digest (identificador inmutable del contenido): docker images --digests | grep tf-labapi docker inspect --format '{{index .RepoDigests 0}}' localhost: $REGISTRY_PORT /tf-lab-api:v1
7. NOTA de seguridad/infra:
Con HTTP (sin TLS) Docker acepta localhost/127.0.0.0/8 sin configurar nada.
Para un registro remoto por HTTP hay que agregarlo en /etc/docker/daemon.json -> \"insecureregistries\": [\"registry.miempresa.local\"] y reiniciar el daemon (sudo systemctl restart docker).
En producción: TLS con certificados, auth (token o htpasswd) y borrado de tags viejos.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica

automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Instalar y levantar el registry local
La forma recomendada (sin instalar nada en el host) es el contenedor oficial:
docker volume create tf-lab-registry-data
docker run -d --name tf-lab-registry \
-p 5000:5000 \
-v tf-lab-registry-data:/var/lib/registry \
registry:2

Alternativa "instalada" en Debian/Ubuntu: sudo apt install docker-registry
(servicio en el puerto 5000, datos en /var/lib/docker-registry ).

Verificar la API (catálogo vacío al inicio):
curl -s http://localhost:5000/v2/_catalog ; echo

# {"repositories":[]}

Construir la imagen propia y subirla
cd /tmp/lab-docker-registry
docker build -t tf-lab-api:1.0 -f app/Dockerfile app
docker tag tf-lab-api:1.0 localhost:5000/tf-lab-api:v1
docker push localhost:5000/tf-lab-api:v1

Clave: el nombre de la imagen debe llevar el prefijo host:puerto/ del registry;
eso es lo que le dice al daemon a dónde hacer push .

Consultar el catálogo y los tags:
curl -s http://localhost:5000/v2/_catalog ; echo
curl -s http://localhost:5000/v2/tf-lab-api/tags/list ; echo

"Perder" la imagen local y recuperarla con `pull`
docker rmi tf-lab-api:1.0 localhost:5000/tf-lab-api:v1
docker pull localhost:5000/tf-lab-api:v1
docker run -d --name tf-lab-api-run -p 18080:8000 localhost:5000/tf-lab-api:v1
curl -s http://localhost:18080/ ; echo
# {"service": "tf-lab-api", "status": "ok", "path": "/"}

Digest: identificador inmutable del contenido
docker images --digests | grep tf-lab-api
docker inspect --format '{{index .RepoDigests 0}}' localhost:5000/tf-lab-api:v1
# localhost:5000/tf-lab-api@sha256:...

Los tags son mutables; el sha256 no. En producción se despliega por digest.

Notas de seguridad e infraestructura
HTTP sin TLS: Docker acepta localhost / 127.0.0.0/8 sin configuración extra.

Para un registry remoto por HTTP hay que declararlo en /etc/docker/daemon.json :
{ "insecure-registries": ["registry.miempresa.local:5000"] }

y reiniciar el daemon ( sudo systemctl restart docker ).
Producción: TLS con certificados, autenticación ( htpasswd o token),
y política de borrado de tags viejos ( REGISTRY_STORAGE_DELETE_ENABLED=true + garbage collect).

Verificación automática
bash 02/soluciones/05_lab_registry_privado_push_pull.answers.sh

Comprueba: el registry responde, el catálogo contiene tf-lab-api con tag v1 , la imagen se
recuperó con pull , el contenedor responde en :18080 , hay RepoDigest y los datos quedaron
persistidos en el volumen del registry.

devops-taskflow · módulo 02 · 05_lab_registry_privado_push_pull

