# Solución — `01_lab_volumenes_y_persistencia.sh`

**Script generador:** `02/scripts/01_lab_volumenes_y_persistencia.sh`
**Escenario creado en:** `/tmp/lab-docker-volumenes`
**Tema:** volúmenes nombrados, bind mounts, persistencia ante destrucción del contenedor y backups con `mariadb-dump`.

---

## 1. Generar el escenario

```bash
bash 02/scripts/01_lab_volumenes_y_persistencia.sh
cd /tmp/lab-docker-volumenes
ls -la          # debe mostrar init.sql
cat init.sql
```

Prerrequisos:

```bash
docker version          # daemon arriba
docker info | head
```

---

## 2. Volumen nombrado

```bash
docker volume create mariadb_taskflow_vol
docker volume inspect mariadb_taskflow_vol --format '{{.Name}} -> {{.Mountpoint}} ({{.Driver}})'
```

Salida típica:

```
mariadb_taskflow_vol -> /var/lib/docker/volumes/mariadb_taskflow_vol/_data (local)
```

> **Clave:** el volumen es un objeto de Docker con lifecycle propio. Se crea **vacío**
> en el primer uso y **sobrevive** a `docker rm`.

---

## 3. Levantar MariaDB con volumen + bind mount del SQL de init

```bash
docker run -d \
  --name db-vol-test \
  -e MARIADB_ROOT_PASSWORD=secret \
  -v mariadb_taskflow_vol:/var/lib/mysql \
  -v /tmp/lab-docker-volumenes/init.sql:/docker-entrypoint-initdb.d/init.sql:ro \
  mariadb:11.4
```

**Esperar a que esté realmente lista** (el init SQL corre una sola vez, con el datadir vacío):

```bash
docker logs -f db-vol-test
# ... [Note] /usr/local/bin/docker-entrypoint.sh: running /docker-entrypoint-initdb.d/init.sql
# ... [Server] Ready for connections. Version: '11.4.x'  socket: '/run/mysqld/mysqld.sock'
# Ctrl+C para salir del -f
```

Verificación rápida de que ya responde:

```bash
until docker exec db-vol-test mariadb-admin ping -uroot -psecret --silent; do sleep 1; done
echo "MariaDB arriba"
```

### 3.1 — Ver los datos

```bash
docker exec db-vol-test mariadb -uroot -psecret -e 'SELECT * FROM taskflow.tareas;'
```

```
+----+----------------------------+
| id | titulo                     |
+----+----------------------------+
|  1 | Aprender Volumenes Docker  |
|  2 | Configurar MariaDB Persist |
+----+----------------------------+
```

**Comprobación de que usa el volumen** (no el disco del contenedor):

```bash
docker inspect db-vol-test --format '{{range .Mounts}}{{.Name}} => {{.Destination}} ({{.Type}}){{"\n"}}{{end}}'
```

---

## 4. Destruir el contenedor y verificar que los datos NO se pierden

```bash
docker rm -f db-vol-test
docker ps -a | grep db-vol-test       # sin resultados → eliminado
docker volume ls | grep mariadb       # el volumen SIGUE ahí
```

Levantar un contenedor **nuevo** apuntando al **mismo volumen**:

```bash
docker run -d \
  --name db-vol-test-2 \
  -e MARIADB_ROOT_PASSWORD=secret \
  -v mariadb_taskflow_vol:/var/lib/mysql \
  mariadb:11.4

until docker exec db-vol-test-2 mariadb-admin ping -uroot -psecret --silent; do sleep 1; done

docker exec db-vol-test-2 mariadb -uroot -psecret -e 'SELECT COUNT(*) AS filas FROM taskflow.tareas;'
```

```
+-------+
| filas |
+-------+
|     2 |
+-------+
```

✔ **2 filas** → persistencia confirmada.

> ⚠️ **No** agregues de nuevo `-v .../init.sql:/docker-entrypoint-initdb.d/` con el
> datadir ya poblado: el entrypoint **ignora** los `init.sql` si `/var/lib/mysql` no
> está vacío. Ese es justamente el error clásico del lab.

---

## 5. Backup (`mariadb-dump`)

### Opción A — dump de la base completa del lab (la pedida por la consigna)

```bash
mkdir -p /tmp/lab-docker-volumenes/backup

docker exec db-vol-test-2 mariadb-dump \
  -uroot -psecret \
  --single-transaction \
  --routines --triggers \
  taskflow > /tmp/lab-docker-volumenes/backup/dump.sql

ls -lh backup/dump.sql
head -20 backup/dump.sql
grep -c "INSERT INTO" backup/dump.sql
```

> El `> archivo` corre en **tu host**, no en el contenedor: por eso no hace falta redirigir
> dentro de `docker exec`. Alternativa equivalente por stdout puro:
> `docker exec db-vol-test-2 sh -c 'mariadb-dump -uroot -psecret taskflow' > backup/dump.sql`

### Opción B — todos los datos de todas las bases

```bash
docker exec db-vol-test-2 mariadb-dump -uroot -psecret --all-databases > backup/dump-all.sql
```

---

## 6. Prueba de fuego: restaurar el backup en un contenedor limpio

```bash
docker rm -f db-vol-test-2
docker volume rm mariadb_taskflow_vol          # ahora sí destruís el volumen
docker volume create mariadb_taskflow_vol

docker run -d --name db-restore \
  -e MARIADB_ROOT_PASSWORD=secret \
  -v mariadb_taskflow_vol:/var/lib/mysql \
  mariadb:11.4

until docker exec db-restore mariadb-admin ping -uroot -psecret --silent; do sleep 1; done

# restaurar: creá la base e importá
docker exec db-restore mariadb -uroot -psecret -e 'CREATE DATABASE IF NOT EXISTS taskflow;'
docker exec -i db-restore mariadb -uroot -psecret taskflow < backup/dump.sql

docker exec db-restore mariadb -uroot -psecret -e 'SELECT * FROM taskflow.tareas;'
```

Los 2 registros vuelven. ✔ **El backup es tu red de seguridad real.**

---

## 7. Resumen de conceptos

| Concepto | Comando clave | ¿Sobrevive `docker rm`? |
|---|---|---|
| Volumen nombrado | `docker volume create` | **Sí** |
| Bind mount (`init.sql`) | `-v /ruta/host:/ruta/cont:ro` | Sí (lo que vive es el host) |
| Capa writable del contenedor | `/var/lib/mysql` sin `-v` | **No** |
| Identidad del volumen | `docker volume inspect` | — |

```bash
docker system df -v | sed -n '/VOLUMES/,/^$/p'   # uso real de volúmenes
```

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `init.sql` no se ejecutó | El datadir ya tenía datos | `docker volume rm` + contenedor nuevo, o correrlo manualmente |
| `Access denied for user 'root'` | MariaDB aún inicializando | Esperar `Ready for connections` en `docker logs` |
| Los datos se pierden al borrar | Olvidaste `-v vol:/var/lib/mysql` | Revisar con `docker inspect --format '{{json .Mounts}}'` |
| Dump con `1064 syntax error` | Dump de MariaDB restaurado en MySQL o viceversa | Usar `mariadb-dump`/`mariadb` del mismo motor |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/01_lab_volumenes_y_persistencia.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 01_lab_volumenes_y_persistencia
```

## 9. Limpieza

```bash
docker rm -f db-vol-test db-vol-test-2 db-restore 2>/dev/null || true
docker volume rm mariadb_taskflow_vol
cd /
rm -rf /tmp/lab-docker-volumenes
```
