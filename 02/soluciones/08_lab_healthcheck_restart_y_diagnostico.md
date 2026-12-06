# Solución — `08_lab_healthcheck_restart_y_diagnostico.sh`

**Script generador:** `02/scripts/08_lab_healthcheck_restart_y_diagnostico.sh`
**Escenario creado en:** `/tmp/lab-docker-health`
**Respuesta ejecutable:** `02/soluciones/08_lab_healthcheck_restart_y_diagnostico.answers.sh`
**Tema:** `HEALTHCHECK`, políticas de reinicio (`--restart`) y diagnóstico en vivo.

---

## 1. Imagen con healthcheck y contenedor con restart

```bash
cd /tmp/lab-docker-health
docker build -t tf-lab-web:1.0 -f app/Dockerfile app
docker run -d --name tf-lab-web --restart unless-stopped -p 18090:8000 tf-lab-web:1.0
```

El `HEALTHCHECK` del Dockerfile consulta `/health` cada 5 s. También se puede declarar
por CLI (`--health-cmd`, `--health-interval`, `--health-retries`, `--health-start-period`),
y esas flags **pisan** al de la imagen.

## 2. Estados de salud

```bash
docker ps --filter name=tf-lab-web                 # (health: starting) -> (healthy)
docker inspect --format '{{json .State.Health}}' tf-lab-web | python3 -m json.tool
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:18090/health    # 200
```

## 3. Dependencia caída: `unhealthy` **sin** reiniciar

```bash
docker exec tf-lab-web touch /tmp/unhealthy        # la app empieza a devolver 503
sleep 20
docker inspect --format '{{.State.Health.Status}}' tf-lab-web    # unhealthy
docker inspect --format '{{.RestartCount}}' tf-lab-web           # 0: no reinicia
docker exec tf-lab-web rm -f /tmp/unhealthy        # se recupera solo
```

> **Clave:** el healthcheck **informa** el estado; **no reinicia** el contenedor.
> El reinicio lo define la política de restart (o un orquestador como k8s/Compose/Swarm).

## 4. Política de reinicio: una app que crashea

No sirve `docker exec ... kill 1` (el kernel ignora SIGKILL/SIGTERM al PID 1 de un
namespace si no tiene manejador instalado) ni `docker kill` (cuenta como **parada
manual** y la política no actúa). La forma realista es que la app termine con error:

```bash
docker run -d --name tf-lab-crash --restart=on-failure:5 alpine:3.20 sh -c 'exit 1'
sleep 18
docker inspect --format 'reintentos={{.RestartCount}} estado={{.State.Status}}' tf-lab-crash
# reintentos=5 estado=exited   -> on-failure:5 se da por vencido
docker update --restart=no tf-lab-crash && docker rm -f tf-lab-crash
```

| Política | Comportamiento |
|---|---|
| `no` (default) | nunca reinicia |
| `always` | siempre, incluso tras reboot del daemon |
| `unless-stopped` | como `always`, salvo que lo pares vos con `docker stop` |
| `on-failure[:N]` | sólo si sale con código ≠ 0, hasta N reintentos |

Se puede cambiar en caliente: `docker update --restart=on-failure:5 tf-lab-web`.

## 5. Diagnóstico

```bash
docker logs --tail 20 --timestamps tf-lab-web
docker top tf-lab-web
docker stats --no-stream
timeout 5 docker events --filter container=tf-lab-web --since 10m
```

## 6. Verificación automática

```bash
bash 02/soluciones/08_lab_healthcheck_restart_y_diagnostico.answers.sh
```

Comprueba: pasa a `healthy`, marca `unhealthy` al caer la dependencia, el HTTP vuelve
a 200, el crash-loop reintentó y se detuvo tras el límite, y la política quedó en
`unless-stopped`.

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/08_lab_healthcheck_restart_y_diagnostico.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 08_lab_healthcheck_restart_y_diagnostico
```

## 7. Limpieza

```bash
bash 02/cleanup/08_lab_healthcheck_restart_y_diagnostico.cleanup.sh
```
