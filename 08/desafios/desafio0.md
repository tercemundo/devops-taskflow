MÓDULO 08 · PROYECTO INTEGRADOR

00_setup_entorno_integrador
Desafío · 00_setup_entorno_integrador

Objetivo
Resolver el ejercicio 00_setup_entorno_integrador del módulo 08. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Namespace

taskflow-app

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Qué comprueba (y por qué)
toolchain
clúster
registry
red
containerd
pull real

docker, kubectl, helm, k3d, curl, python3
k3d tf-lab responde + ingressClass traefik
:5000 responde /v2/
registry en k3d-tf-lab (alcanzable desde los nodos)
certs.d HTTP en cada nodo
crictl pull desde un nodo (no desde el host)

ChequeoSi falla, qué rompe después ingressClass traefik El Ingress del lab 04 queda sin
controlador (404 eterno) registry en la red ImagePullBackOff en los labs 03–05 certs.d HTTP server
gave HTTP response to HTTPS client al bajar la imagen pull realEl push "exitoso" del lab 02
esconde un ImagePullBackOff futuro

El problema central: el clúster no ve `127.0.0.1:5000`
El registry vive fuera del clúster, en el host. Dentro de un pod, localhost / 127.0.0.1 es el propio
pod, no el host:
host
clúster k3d
┌─────────────────┐
┌──────────────────────────────┐
│ registry :5000 │
│ pod → localhost:5000 ✗ (él mismo) │
│ (127.0.0.1)
│
│
│
└─────────────────┘
└──────────────────────────────┘
│
▲
└──── red k3d-tf-lab ──────────┘
(nombre: taskflow-cicd-registry:5000)

La solución es aditiva (sin recrear el clúster), en dos pasos:
1. Conectar el contenedor del registry a la red del clúster.
docker network connect k3d-tf-lab taskflow-cicd-registry
# ahora el nombre resuelve: taskflow-cicd-registry:5000

2. Decirle a containerd que ese host es HTTP.
# /var/lib/rancher/k3s/agent/etc/containerd/certs.d/taskflow-cicd-registry:5000/hosts.toml
server = "http://taskflow-cicd-registry:5000"
[host."http://taskflow-cicd-registry:5000"]
capabilities = ["pull", "resolve", "push"]

Sin el segundo paso, containerd asume HTTPS y el registry (HTTP plano) responde con texto claro:
failed to do request: ... server gave HTTP response to HTTPS client

Por qué los dos pasos. El primero resuelve el nombre; el segundo
define el esquema (HTTP vs HTTPS). Con uno solo, el pull sigue fallando:
o no resuelve, o intenta TLS contra un puerto sin TLS.

Verificar de verdad: pull desde un nodo
Un docker pull en el host no prueba nada: el clúster usa containerd, no el daemon de Docker. Se
prueba con crictl dentro de un nodo:
docker exec k3d-tf-lab-server-0 \
crictl pull taskflow-cicd-registry:5000/taskflow-api:1.0.0
# Image is up to date for sha256:...

host:
nodo k3d:

docker pull
crictl pull

→ usa el daemon de Docker
→ usa containerd (lo que realmente corre los pods)

La lección. Probar el camino que usa el clúster, no el cómodo. Un pull que
funciona en el host puede fallar en el nodo por DNS, certs.d o red.

Cómo se referencia la imagen (para los labs siguientes)
ContextoReferencia Desde el host ( docker build/push ) 127.0.0.1:5000/taskflow-api:<tag> Desde el
clúster (manifiestos/chart) taskflow-cicd-registry:5000/taskflow-api:<tag>
Por eso app/k8s/*.yaml y el chart Helm usan taskflow-cicd-registry:5000/... . Usar
localhost:5000 en un manifiesto es un ImagePullBackOff garantizado.

Verificaciones del `answers.sh`
#Verificación 1Las 6 herramientas están en el PATH 2El clúster responde y existe ingressClass
traefik 3El registry responde en 127.0.0.1:5000 4El registry está en la red k3d-tf-lab (si no, se
conecta) 5 certs.d HTTP configurado en cada nodo (si no, se configura) 6Pull real desde un nodo
con crictl
RESULTADO: entorno listo para los labs 01..05

Si el paso 6 avisa "aún no hay taskflow-api:1.0.0", es correcto antes del lab
02: no es un fallo, sólo indica que la imagen todavía no se publicó.

Errores comunes
SíntomaCausaSolución kubectl: command not found PATH sin devops-taskflow-tools/bin export
PATH=/home/devops/devops-taskflow-tools/bin:$PATH ingressClass traefik no existeClúster
recreado sin TraefikRecrear con Traefik o instalar el controlador registry no respondeStack del
módulo 04 apagadoLevantarlo server gave HTTP response to HTTPS client Falta
certs.d/hosts.toml Configurarlo (paso 5 del answers) no such host: taskflow-cicdregistry Registry fuera de k3d-tf-lab docker network connect Pull OK en host, falla en podsSe
probó Docker, no containerdProbar con crictl en el nodo

Notas de seguridad
Los pasos son aditivos y reversibles: docker network disconnect deshace
la conexión; el hosts.toml se puede borrar.
No se reinicia el clúster ni se toca ningún namespace de trabajo.
No se imprimen credenciales: el registry local del curso no usa auth.

devops-taskflow · módulo 08 · 00_setup_entorno_integrador

