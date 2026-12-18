MÓDULO 02 · DOCKER & COMPOSE

HEALTHCHECK, politica de reinicio y
diagnostico
Desafío · 08_lab_healthcheck_restart_y_diagnostico

Objetivo
Resolver el ejercicio HEALTHCHECK, politica de reinicio y diagnostico del módulo 02. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-health

Imágenes

18091:8000, on-failure:5, python:3.12-slim

Consigna
1. Construye la imagen (el HEALTHCHECK ya viene declarado en el Dockerfile): docker build -t tflab-web:1.0 -f app/Dockerfile app
2. Levántala con política de reinicio: docker run -d --name tf-lab-web \\ --restart unless-stopped \\ p 18090:8000 \\ tf-lab-web:1.0 # Variante equivalente SIN healthcheck en la imagen (flags en
línea): docker run -d --name tf-lab-cli --restart unless-stopped -p 18091:8000 \\ --healthcmd='python3 -c \"import
urllib.request;urllib.request.urlopen(\\\"http://localhost:8000/health\\\")\"' \\ --health-interval=5s -health-timeout=3s --health-retries=3 --health-start-period=10s \\ python:3.12-slim sh -c 'python3 m http.server 8000 & sleep infinity' # (las flags -CLI tienen prioridad sobre el HEALTHCHECK de la
imagen)
2. Observá el estado pasar de (health: starting) a (healthy): watch -n1 'docker ps --format \"table
{{.Names}}\\t{{.Status}}\"' # Ctrl+C para salir docker inspect --format '{{json .State.Health}}'
tf-lab-web | python3 -m json.tool docker inspect --format '{{.State.Health.Status}} tras
{{.RestartCount}} reinicios'
3. Simulá una dependencia caída (NO reinicia el contenedor, sólo lo pone unhealthy): docker exec
tf-lab-web touch /tmp/unhealthy sleep 20 && docker inspect --format '{{.State.Health.Status}}' tflab-web # unhealthy curl -s -o /dev/null -w '%{http_code}\n' http://localhost:18090/health # 503
docker exec tf-lab-web rm -f /tmp/unhealthy # se recupera solo
4. Simulá una app que CRASHEA: mirá la política de reinicio en acción: # OJO: no podés matar al
PID 1 desde adentro (el kernel ignora SIGKILL/SIGTERM # que no tengan manejador dentro del
namespace) ni con 'docker kill' (eso cuenta # como parada manual y la política NO actúa). La
forma realista es que la APP # termine con error => un contenedor crash-loop: docker run -d -name tf-lab-crash --restart=on-failure:5 alpine:3.20 sh -c 'exit 1' sleep 15 docker inspect --format
'reintentos={{.RestartCount}} estado={{.State.Status}} exit={{.State.ExitCode}}' tf-lab-crash
# RestartCount sube 0..5 y el contenedor queda 'exceeded' (límite de on-failure:5) # Probá
también con 'always' o 'unless-stopped' y compará: docker update --restart=always tf-lab-crash #
se puede cambiar en caliente docker start tf-lab-crash && sleep 10 && docker inspect --format
'reintentos={{.RestartCount}}' tf-lab-crash docker update --restart=no tf-lab-crash && docker rm
-f tf-lab-crash

5. Diagnóstico en vivo: docker ps -a --filter name=tf-lab-web docker logs --tail 20 --timestamps tflab-web docker top tf-lab-web timeout 5 docker events --filter container=tf-lab-web --since 10m #
Ctrl+C docker stats --no-stream
6. Políticas de reinicio (elegí según el caso): no (default) | always | unless-stopped | onfailure[:max-reintentos] docker update --restart=on-failure:5 tf-lab-web # se puede cambiar en
caliente
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Imagen con healthcheck y contenedor con restart
cd /tmp/lab-docker-health
docker build -t tf-lab-web:1.0 -f app/Dockerfile app
docker run -d --name tf-lab-web --restart unless-stopped -p 18090:8000 tf-lab-web:1.0

El HEALTHCHECK del Dockerfile consulta /health cada 5 s. También se puede declarar por CLI ( -health-cmd , --health-interval , --health-retries , --health-start-period ), y esas flags pisan al
de la imagen.

Estados de salud
docker ps --filter name=tf-lab-web
# (health: starting) -> (healthy)
docker inspect --format '{{json .State.Health}}' tf-lab-web | python3 -m json.tool
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:18090/health
# 200

Dependencia caída: `unhealthy` **sin** reiniciar
docker exec tf-lab-web touch /tmp/unhealthy
# la app empieza a devolver 503
sleep 20
docker inspect --format '{{.State.Health.Status}}' tf-lab-web
# unhealthy
docker inspect --format '{{.RestartCount}}' tf-lab-web
# 0: no reinicia
docker exec tf-lab-web rm -f /tmp/unhealthy
# se recupera solo

Clave: el healthcheck informa el estado; no reinicia el contenedor.
El reinicio lo define la política de restart (o un orquestador como k8s/Compose/Swarm).

Política de reinicio: una app que crashea
No sirve docker exec ... kill 1 (el kernel ignora SIGKILL/SIGTERM al PID 1 de un namespace si no
tiene manejador instalado) ni docker kill (cuenta como **parada manual** y la política no actúa).
La forma realista es que la app termine con error:
docker run -d --name tf-lab-crash --restart=on-failure:5 alpine:3.20 sh -c 'exit 1'
sleep 18
docker inspect --format 'reintentos={{.RestartCount}} estado={{.State.Status}}' tf-lab-crash
# reintentos=5 estado=exited
-> on-failure:5 se da por vencido
docker update --restart=no tf-lab-crash && docker rm -f tf-lab-crash

PolíticaComportamiento no (default)nunca reinicia always siempre, incluso tras reboot del daemon
unless-stopped como always , salvo que lo pares vos con docker stop on-failure[:N] sólo si sale
con código ≠ 0, hasta N reintentos
Se puede cambiar en caliente: docker update --restart=on-failure:5 tf-lab-web .

Diagnóstico
docker logs --tail 20 --timestamps tf-lab-web
docker top tf-lab-web
docker stats --no-stream
timeout 5 docker events --filter container=tf-lab-web --since 10m

Verificación automática
bash 02/soluciones/08_lab_healthcheck_restart_y_diagnostico.answers.sh

Comprueba: pasa a healthy , marca unhealthy al caer la dependencia, el HTTP vuelve a 200, el
crash-loop reintentó y se detuvo tras el límite, y la política quedó en unless-stopped .

devops-taskflow · módulo 02 · 08_lab_healthcheck_restart_y_diagnostico

