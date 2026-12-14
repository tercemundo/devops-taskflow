# Solución — `04_docker_commit_simple.sh`

**Script generador:** `02/inicial/scripts/04_docker_commit_simple.sh`
**Tema:** `docker commit` — crear una imagen nueva a partir de los cambios de un contenedor.

---

## 0. Generar el escenario

```bash
bash 02/inicial/scripts/04_docker_commit_simple.sh
```

El script ya deja `alpine:latest` descargada.

---

## 1. Crear un contenedor y hacer cambios dentro

**Opción A: Interactiva (para explorar)**
```bash
docker run -it --name mi-alpine alpine:latest sh
# Dentro del contenedor:
echo "hola desde commit" > /mensaje.txt
exit
```

**Opción B: Una sola línea (para scripts/CI)**
```bash
docker run --name mi-alpine alpine:latest sh -c 'echo "hola desde commit" > /mensaje.txt'
```

Ambas crean un contenedor llamado `mi-alpine` con el archivo `/mensaje.txt` adentro.

---

## 2. Ver el contenedor (estado Exited)

```bash
docker ps -a --filter name=mi-alpine
```

```
CONTAINER ID   IMAGE       COMMAND   CREATED         STATUS                     NAMES
a1b2c3d4e5f6   alpine:latest "sh"    10 seconds ago  Exited (0) 5 seconds ago   mi-alpine
```

- `Exited (0)` = terminó bien (código 0).
- El contenedor **persiste** con sus cambios hasta que lo borrás.

---

## 3. **Hacer commit** (crear imagen nueva)

```bash
docker commit mi-alpine mi-usuario/mi-alpine:v1
```

- `mi-alpine` = nombre o ID del contenedor origen.
- `mi-usuario/mi-alpine:v1` = nombre de la imagen nueva (repositorio:tag).

Salida:
```
sha256:newhash...
```

La imagen nueva contiene **todas las capas de alpine + una capa extra** con el archivo `/mensaje.txt`.

---

## 4. Verificar la imagen nueva

```bash
docker images mi-usuario/mi-alpine
```

```
REPOSITORY             TAG   IMAGE ID       CREATED         SIZE
mi-usuario/mi-alpine   v1    abc123...      5 seconds ago   8.1MB
```

> El tamaño es ligeramente mayor que alpine (~7.8 MB) por la capa extra.

---

## 5. Probar la imagen nueva

```bash
docker run --rm mi-usuario/mi-alpine:v1 cat /mensaje.txt
# hola desde commit
```

¡El archivo persiste en la imagen!

---

## 6. Inspeccionar capas (history)

```bash
docker history mi-usuario/mi-alpine:v1
docker history alpine:latest
```

Verás que `mi-alpine:v1` tiene **una capa más** al principio (la del commit).

---

## 7. Commit con metadata (autor, mensaje, CMD)

```bash
docker commit \
  --author "Tu Nombre <tu@email.com>" \
  --message "Agrega archivo mensaje.txt" \
  --change 'CMD ["cat", "/mensaje.txt"]' \
  mi-alpine mi-usuario/mi-alpine:v2
```

- `--author` = metadato de autor.
- `--message` = mensaje del commit (como git).
- `--change` = instrucciones de Dockerfile para aplicar (CMD, ENTRYPOINT, ENV, EXPOSE, etc.).

Ahora la imagen v2 **ejecuta el CMD por defecto**:

```bash
docker run --rm mi-usuario/mi-alpine:v2
# hola desde commit
```

---

## 8. Limpieza

```bash
docker rm -f mi-alpine 2>/dev/null || true
docker rmi mi-usuario/mi-alpine:v1 mi-usuario/mi-alpine:v2 2>/dev/null || true
```

---

## Verificaciones

| # | Qué comprueba | Cómo |
|---|---|---|
| 1 | Contenedor `mi-alpine` existe tras correr | `docker ps -a --filter name=mi-alpine -q` no vacío |
| 2 | `docker commit` crea imagen | `docker images mi-usuario/mi-alpine:v1 -q` no vacío |
| 3 | Imagen nueva tiene el archivo | `docker run --rm mi-usuario/mi-alpine:v1 cat /mensaje.txt` = "hola desde commit" |
| 4 | Commit con `--change CMD` ejecuta al arrancar | `docker run --rm mi-usuario/mi-alpine:v2` imprime el mensaje |

---

## Errores frecuentes

1. **`docker commit` no guarda cambios de volúmenes** → Los volúmenes (`-v`) son externos al contenedor; `commit` solo captura el **filesystem del contenedor** (capas R/W).
2. **Imagen muy grande** → Cada `commit` agrega una capa. Para imágenes de producción, usá `Dockerfile` + `docker build` (multi-stage, cache, etc.). `commit` es para pruebas rápidas o debugging.
3. **`Error: No such container`** → El contenedor ya fue borrado (`docker rm`). Commit antes de borrar.

---

## Cuándo usar `docker commit` vs `Dockerfile`

| Caso | Usá |
|---|---|
| Debug rápido, probar un cambio a mano | `docker commit` |
| Imagen reproducible, versionable, para prod | `Dockerfile` + `docker build` |
| Capturar estado de un contenedor corriendo | `docker commit` |
| CI/CD, builds automatizados | `Dockerfile` |

---

## Limpieza

```bash
bash 02/inicial/cleanup/04_docker_commit_simple.cleanup.sh
```
