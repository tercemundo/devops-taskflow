# Solución — `03_lab_redes_aisladas_compose.sh`

**Script generador:** `02/scripts/03_lab_redes_aisladas_compose.sh`
**Escenario creado en:** `/tmp/lab-docker-redes`
**Tema:** *race condition* por `depends_on` sin healthcheck, redes internas de Docker Compose y `healthcheck` real de MariaDB.

---

## 1. Generar el escenario

```bash
bash 02/scripts/03_lab_redes_aisladas_compose.sh
cd /tmp/lab-docker-redes
cat compose.broken.yaml
```

---

## 2. Paso 1 — reproducir el fallo

```bash
docker compose -f compose.broken.yaml up
```

Salida esperada (intercalada, orden no determinista):

```
db-1     | 2026-11-30 ... [Note] Server socket created on TCP/IP port 0.0.0.0
api-1    | python -c '... create_connection(("db",3306),2) ...'
api-1    | ConnectionRefusedError: [Errno 111] Connection refused
api-1    | exited with code 1
db-1     | 2026-11-30 ... [Note] Ready for connections.
```

**Diagnóstico:** `depends_on: - db` solo espera a que el *contenedor* se cree y
lance su proceso principal (PID 1). **No espera** a que MariaDB acepte conexiones.
Ese es el *race condition*.

```bash
docker compose -f compose.broken.yaml down
```

**Segundo problema (de seguridad):** `ports: "3306:3306"` publica MariaDB en
`0.0.0.0:3306` de tu host: cualquier proceso local (o red externa, si hay firewall
abierto) puede conectarse y, además, con `MARIADB_ROOT_PASSWORD=rootsecret`.

---

## 3. Paso 2 — crear `compose.fixed.yaml`

```bash
cat > compose.fixed.yaml <<'EOF'
name: taskflow-redes

services:
  db:
    image: mariadb:11.4
    environment:
      MARIADB_ROOT_PASSWORD: rootsecret
      MARIADB_DATABASE: taskflow
    # ✅ SIN "ports": la DB no se publica en el host; sólo alcanzable en backend-net
    networks:
      - backend-net          # ✅ sólo la red interna
    volumes:
      - db_data:/var/lib/mysql
    healthcheck:
      # ✅ healthcheck real de MariaDB (script oficial de la imagen)
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 5s
      timeout: 5s
      retries: 12
      start_period: 30s      # le damos tiempo a inicializar el InnoDB + init SQL

  api:
    image: python:3.12-slim
    command:
      - sh
      - -c
      - |
        python -c 'import socket; s=socket.create_connection(("db", 3306), 2); print("DB CONECTADA OK", flush=True)' &&
        sleep 3600
    depends_on:
      db:
        condition: service_healthy     # ✅ espera el healthcheck, no el proceso
    networks:
      - backend-net          # ✅ habla con la DB
      - frontend-net         # ✅ expone la API hacia afuera
    ports:
      - "8080:8000"          # la única puerta pública, y de la API (ajustá el puerto real)

networks:
  frontend-net: {}
  backend-net:
    internal: true           # ✅ sin salida a Internet ni hacia el host

volumes:
  db_data:
EOF
```

> Nota sobre `ports` del `api`: como la imagen corre `python -c ... sleep` sin
> servidor HTTP, la línea `ports` es orientativa. Lo importante del lab es que
> **la DB no tenga `ports`**.

---

## 4. Paso 3 — levantar la versión corregida

```bash
docker compose -f compose.fixed.yaml up -d
docker compose -f compose.fixed.yaml ps
```

Estado esperado:

```
NAME            STATUS                    ...
taskflow-redes-db-1    Up (healthy)      ← healthcheck OK
taskflow-redes-api-1   Up                ← sólo arrancó después
```

Verificar que `api` arrancó **después** de que `db` estuviera sano:

```bash
docker compose -f compose.fixed.yaml logs api | grep "DB CONECTADA OK"
docker inspect taskflow-redes-db-1 --format 'Health: {{.State.Health.Status}} ({{.State.Health.Log}})'
docker compose -f compose.fixed.yaml logs -f db --since 10m | grep -i 'ready for connections'
```

Detalle del healthcheck (muestra las últimas 3 corridas):

```bash
docker inspect taskflow-redes-db-1 --format '{{json .State.Health}}' | python3 -m json.tool
```

---

## 5. Paso 4 — demostrar el aislamiento de redes

```bash
docker network ls | grep -E 'frontend|backend'
```

Más explícito:

```bash
docker network inspect taskflow-redes_backend-net \
  --format '{{range .Containers}}contenedor: {{.Name}}  ip: {{.IPv4Address}}{{"\n"}}{{end}}'
# → db-1 y api-1

docker network inspect taskflow-redes_frontend-net \
  --format '{{range .Containers}}contenedor: {{.Name}}  ip: {{.IPv4Address}}{{"\n"}}{{end}}'
# → sólo api-1
```

### Prueba negativa: un contenedor *sólo* en `frontend-net` NO llega a la DB

```bash
docker run --rm --network taskflow-redes_frontend-net python:3.12-slim \
  python -c 'import socket; socket.create_connection(("db",3306),3)' \
  && echo "FALLO DE AISLAMIENTO" \
  || echo "OK: la DB NO es alcanzable desde frontend-net (NameResolution/Conexión rechazada)"
```

### Prueba positiva: desde `backend-net` sí

```bash
docker run --rm --network taskflow-redes_backend-net python:3.12-slim \
  python -c 'import socket; s=socket.create_connection(("db",3306),5); print("OK: conecta desde backend-net")'
```

### Prueba de que NO se publica en el host

```bash
ss -ltn | grep 3306 || echo "OK: 3306 NO escucha en el host"
docker ps --format '{{.Names}}\t{{.Ports}}'
# → db no debe mostrar 0.0.0.0:3306->3306/tcp
```

---

## 6. Verificación final de la consigna

```bash
docker compose -f compose.fixed.yaml config --services
grep -nE 'internal|service_healthy|healthcheck|ports' compose.fixed.yaml
```

Checklist:

- [x] `ports: 3306:3306` eliminado de `db`
- [x] Dos redes: `frontend-net` y `backend-net` (`internal: true`)
- [x] `db` sólo en `backend-net`
- [x] `api` en ambas redes
- [x] `healthcheck` con `healthcheck.sh --connect --innodb_initialized`
- [x] `depends_on.condition: service_healthy`

---

## 7. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `healthy` nunca llega | `start_period` muy corto para InnoDB | Subí `start_period: 30s` y `retries: 12` |
| `service_healthy` desconocido | Versión vieja de Compose | Docker Compose v2 (plugin `docker compose`, con espacio) |
| `api` resuelve `db` pero no conecta | Contenedores en redes distintas | Ambos deben compartir `backend-net` |
| Desde el host no llego a `db` | Quitaste `ports` (esperado) | Usá una red o un túnel SSH si necesitás acceso |
| `internal: true` rompe `apt`/`pip` | La red interna no tiene salida a Internet | Necesitás una red `backend-net` + otra con NAT para descargas |
| Conflictos de contenedores al re-correr | Contenedores previos vivos | `docker compose -f compose.fixed.yaml down -v` |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/03_lab_redes_aisladas_compose.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 03_lab_redes_aisladas_compose
```

## 8. Limpieza

```bash
docker compose -f compose.fixed.yaml down -v
docker compose -f compose.broken.yaml down -v 2>/dev/null || true
docker network prune -f   # opcional: redes huérfanas
cd /
rm -rf /tmp/lab-docker-redes
```
