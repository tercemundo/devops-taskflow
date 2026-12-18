MÓDULO 02 · DOCKER & COMPOSE

logs con rotacion, docker stats y limpieza
SELECTIVA
Desafío · 09_lab_logs_rotacion_y_stats

Objetivo
Resolver el ejercicio logs con rotacion, docker stats y limpieza SELECTIVA del módulo 02. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-logs

Consigna
1. Arranca un contenedor ruidoso con ROTACION de logs (sólo aplica al crearlo): docker run -d -name tf-lab-noisy \\ --log-opt max-size=2m --log-opt max-file=3 \\ alpine:3.20 sh /dev/stdin
<<<'i=1; while [ \$i -le 20000 ]; do echo \"linea \$i de log\"; i=\$((i+1)); done; sleep 3600' # Con
esos opts, como mucho ocuparás ~6MB (2MB x 3 archivos) en disco
2. Verificá que la rotación quedó aplicada al contenedor: docker inspect --format '{{json
.HostConfig.LogConfig}}' tf-lab-noisy # {\"Type\":\"json-file\",\"Config\":{\"maxsize\":\"2m\",\"max-file\":\"3\"}}
3. Localizá los archivos de log en el host (json-file): LOG=\$(docker inspect --format '{{.LogPath}}'
tf-lab-noisy) echo \ $LOG && ls -lh \$(dirname \ $LOG ) | head tail -c 300 \ $LOG
4. Leé logs con filtros (sin entrar al contenedor): docker logs --tail 5 --timestamps tf-lab-noisy
docker logs --since 10m --until 1m tf-lab-noisy docker logs -f --tail 0 tf-lab-noisy # seguir en vivo
(Ctrl+C) docker logs --until 1s tf-lab-noisy | wc -l
5. Métricas de runtime (no confundir con la app): docker stats --no-stream docker stats --nostream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}' docker stats tflab-noisy --no-stream --format '{{.MemPerc}}'
6. Inventario y consumo del daemon: docker system df docker system df -v | sed -n '1,40p' docker
images -f dangling=true
7. LIMPIEZA SELECTIVA (¡ojo en un host con producción!): # NUNCA corras a la ligera en este
equipo: # docker system prune -a --volumes <- borraria imágenes y datos de otros proyectos #
docker image prune -a <- borra TODA imagen no referenciada # Lo correcto: acotar por
nombre/etiqueta: docker ps -a --filter name=tf-lab- --format '{{.Names}}\t{{.Status}}' docker
images --filter=reference='tf-lab-*' --format '{{.Repository}}:{{.Tag}}' docker stop tf-lab-noisy &&
docker rm tf-lab-noisy # y para el final: bash 02/cleanup/09_...cleanup.sh
8. Si querés rotación GLOBAL de logs (aplica a contenedores nuevos), agregá en
/etc/docker/daemon.json y reiniciá el daemon:
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Contenedor ruidoso con rotación
docker run -d --name tf-lab-noisy \
--log-opt max-size=2m --log-opt max-file=3 \
alpine:3.20 sh -c 'i=1; while [ $i -le 30000 ]; do echo "{\"n\":$i}"; i=$((i+1)); done; sleep
3600'

Con max-size=2m y max-file=3 el log ocupa como máximo ~6 MB (2 MB × 3 archivos). Los -log-opt sólo se pueden fijar al crear el contenedor.
docker inspect --format '{{json .HostConfig.LogConfig}}' tf-lab-noisy
# {"Type":"json-file","Config":{"max-file":"3","max-size":"2m"}}

Dónde viven los logs
docker inspect --format '{{.LogPath}}' tf-lab-noisy
# /var/lib/docker/containers/<id>/<id>-json.log (legible sólo como root)
sudo ls -lh "$(dirname "$(docker inspect --format '{{.LogPath}}' tf-lab-noisy)")"

Leer logs con filtros
docker logs --tail 5 --timestamps tf-lab-noisy
docker logs --since 10m --until 1m tf-lab-noisy
docker logs -f --tail 0 tf-lab-noisy
# seguir en vivo (Ctrl+C)
docker logs tf-lab-noisy | grep -c '"n"'

Métricas e inventario
docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}'
docker system df
docker system df -v | sed -n '1,40p'
docker images -f dangling=true

Verificación automática
bash 02/soluciones/09_lab_logs_rotacion_y_stats.answers.sh

devops-taskflow · módulo 02 · 09_lab_logs_rotacion_y_stats

