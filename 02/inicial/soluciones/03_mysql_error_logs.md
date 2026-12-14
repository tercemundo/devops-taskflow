# Solución — `03_mysql_error_logs.sh`

**Script generador:** `02/inicial/scripts/03_mysql_error_logs.sh`
**Tema:** correr MySQL sin parámetros (falla), ver logs con `docker logs`, y re-correr bien con variables de entorno.

---

## 0. Generar el escenario

```bash
bash 02/inicial/scripts/03_mysql_error_logs.sh
```

El script ya deja `mysql:8.0` descargada.

---

## 1. Correr MySQL SIN parámetros (va a fallar)

```bash
docker run -d --name mysql-mal mysql:8.0
```

- `-d` = detached (segundo plano).
- `--name mysql-mal` = nombre para encontrarlo fácil.

---

## 2. Ver el estado: va a estar "Exited" o "Restarting"

```bash
docker ps -a --filter name=mysql-mal
```

Salida típica:
```
CONTAINER ID   IMAGE       COMMAND                  CREATED         STATUS                     PORTS     NAMES
a1b2c3d4e5f6   mysql:8.0   "docker-entrypoint.s…"   5 seconds ago   Exited (1) 3 seconds ago             mysql-mal
```

- `Exited (1)` = código de salida 1 = **error**.
- MySQL requiere `MYSQL_ROOT_PASSWORD` (o `MYSQL_ALLOW_EMPTY_PASSWORD=yes`).

---

## 3. **Ver los logs de error** (clave del ejercicio)

```bash
docker logs mysql-mal
```

Salida (lo importante):
```
error: database is uninitialized and password option is not specified
  You need to specify one of MYSQL_ROOT_PASSWORD, MYSQL_ALLOW_EMPTY_PASSWORD or MYSQL_RANDOM_ROOT_PASSWORD
```

> **`docker logs`** muestra lo que el contenedor escribió a **stdout/stderr**. Es la forma estándar de debuggear contenedores fallidos.

Otras opciones útiles:
```bash
docker logs --tail 20 mysql-mal      # últimas 20 líneas
docker logs -f mysql-mal             # follow (como tail -f)
docker logs --since 10s mysql-mal    # últimos 10 segundos
docker logs -t mysql-mal             # con timestamps
```

---

## 4. Borrar el contenedor fallido

```bash
docker rm -f mysql-mal
```

- `-f` = force (lo mata si está corriendo y lo borra).

---

## 5. Correr MySQL BIEN (con variables requeridas)

```bash
docker run -d \
  --name mysql-bien \
  -e MYSQL_ROOT_PASSWORD=rootpass \
  -e MYSQL_DATABASE=testdb \
  -e MYSQL_USER=devops \
  -e MYSQL_PASSWORD=devpass \
  mysql:8.0
```

Variables clave de la imagen oficial `mysql`:
| Variable | Qué hace | Obligatoria |
|---|---|---|
| `MYSQL_ROOT_PASSWORD` | Password del usuario `root` | **Sí** (o `MYSQL_ALLOW_EMPTY_PASSWORD=yes`) |
| `MYSQL_DATABASE` | Crea esta BD al iniciar | No |
| `MYSQL_USER` | Crea este usuario | No |
| `MYSQL_PASSWORD` | Password para `MYSQL_USER` | Si usás `MYSQL_USER` |

---

## 6. Verificar que está sano

```bash
# Estado
docker ps --filter name=mysql-bien

# Logs (debería decir "ready for connections")
docker logs mysql-bien | tail -5
```

Salida esperada:
```
mysqld: ready for connections.
Version: '8.0.x'  socket: '/var/run/mysqld/mysqld.sock'  port: 3306  MySQL Community Server
```

---

## 7. Probar conexión desde otro contenedor (cliente MySQL)

```bash
docker run --rm --link mysql-bien:mysql mysql:8.0 \
  mysql -hmysql -udevops -pdevpass -e "SELECT 1;"
```

- `--link mysql-bien:mysql` = hace que `mysql` resuelva al contenedor `mysql-bien` (red legacy, simple para tests).
- `-hmysql` = host `mysql` (el alias del link).
- `-udevops -pdevpass` = usuario/creado arriba.
- `-e "SELECT 1;"` = query de prueba.

Salida:
```
mysql: [Warning] Using a password on the command line interface can be insecure.
+---+
| 1 |
+---+
| 1 |
+---+
```

---

## 8. Limpieza

```bash
docker rm -f mysql-bien
```

---

## Verificaciones

| # | Qué comprueba | Cómo |
|---|---|---|
| 1 | Contenedor sin vars falla con exit code ≠ 0 | `docker inspect mysql-mal --format '{{.State.ExitCode}}'` = "1" |
| 2 | `docker logs` muestra error de password | `docker logs mysql-mal 2>&1 | grep -i "password"` |
| 3 | Contenedor bien queda "Up" | `docker ps --filter name=mysql-bien --format '{{.Status}}'` empieza con "Up" |
| 4 | Logs dicen "ready for connections" | `docker logs mysql-bien | grep -q "ready for connections"` |
| 5 | Cliente MySQL conecta y query OK | `docker run --rm --link mysql-bien:mysql mysql:8.0 mysql -hmysql -udevops -pdevpass -e "SELECT 1;"` |

---

## Errores frecuentes

1. **`Access denied for user 'root'@'localhost'`** → No coinciden las passwords. Verificá que `MYSQL_ROOT_PASSWORD` sea la misma que usás al conectar.
2. **`Can't connect to MySQL server on 'mysql'`** → El contenedor MySQL no está listo aún. Esperá unos segundos o usá `healthcheck` / `dockerize` / script de espera.
3. **`--link` no funciona en redes user-defined** → `--link` solo funciona en la red `bridge` por defecto. En redes custom, usá el nombre del contenedor directamente (DNS interno de Docker).

---

## Limpieza

```bash
bash 02/inicial/cleanup/03_mysql_error_logs.cleanup.sh
```
