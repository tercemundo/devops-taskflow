# Solución — `09_lab_logs_rotacion_y_stats.sh`

**Script generador:** `scripts/02_docker/09_lab_logs_rotacion_y_stats.sh`
**Escenario creado en:** `/tmp/lab-docker-logs`
**Respuesta ejecutable:** `soluciones/02_docker/09_lab_logs_rotacion_y_stats.answers.sh`
**Tema:** logs con rotación (`json-file`), filtros de `docker logs`, `docker stats`, `docker system df` y limpieza **selectiva**.

---

## 1. Contenedor ruidoso con rotación

```bash
docker run -d --name tf-lab-noisy \
  --log-opt max-size=2m --log-opt max-file=3 \
  alpine:3.20 sh -c 'i=1; while [ $i -le 30000 ]; do echo "{\"n\":$i}"; i=$((i+1)); done; sleep 3600'
```

Con `max-size=2m` y `max-file=3` el log ocupa **como máximo ~6 MB** (2 MB × 3 archivos).
Los `--log-opt` sólo se pueden fijar **al crear** el contenedor.

```bash
docker inspect --format '{{json .HostConfig.LogConfig}}' tf-lab-noisy
# {"Type":"json-file","Config":{"max-file":"3","max-size":"2m"}}
```

## 2. Dónde viven los logs

```bash
docker inspect --format '{{.LogPath}}' tf-lab-noisy
# /var/lib/docker/containers/<id>/<id>-json.log  (legible sólo como root)
sudo ls -lh "$(dirname "$(docker inspect --format '{{.LogPath}}' tf-lab-noisy)")"
```

## 3. Leer logs con filtros

```bash
docker logs --tail 5 --timestamps tf-lab-noisy
docker logs --since 10m --until 1m tf-lab-noisy
docker logs -f --tail 0 tf-lab-noisy        # seguir en vivo (Ctrl+C)
docker logs tf-lab-noisy | grep -c '"n"'
```

## 4. Métricas e inventario

```bash
docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}'
docker system df
docker system df -v | sed -n '1,40p'
docker images -f dangling=true
```

## 5. Limpieza SELECTIVA (host con producción)

En este equipo hay otros proyectos corriendo. **Nunca**:

```bash
docker system prune -a --volumes   # borraría imágenes y DATOS de otros proyectos
docker image prune -a              # borra toda imagen no referenciada
docker volume prune                # borra volúmenes "huérfanos" ajenos
```

Lo correcto: acotar por nombre/referencia y borrar explícitamente:

```bash
docker ps -a --filter name=tf-lab- --format '{{.Names}}\t{{.Status}}'
docker images --filter=reference='tf-lab-*' --format '{{.Repository}}:{{.Tag}}'
docker stop tf-lab-noisy && docker rm tf-lab-noisy
```

Rotación **global** para contenedores nuevos, en `/etc/docker/daemon.json`:

```json
{ "log-driver": "json-file", "log-opts": { "max-size": "10m", "max-file": "3" } }
```

(requiere `sudo systemctl restart docker`; no aplica retroactivamente).

## 6. Verificación automática

```bash
bash soluciones/02_docker/09_lab_logs_rotacion_y_stats.answers.sh
```

## 7. Limpieza

```bash
bash cleanup/02_docker/09_lab_logs_rotacion_y_stats.cleanup.sh
```
