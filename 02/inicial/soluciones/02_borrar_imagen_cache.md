# Solución — `02_borrar_imagen_cache.sh`

**Script generador:** `02/inicial/scripts/02_borrar_imagen_cache.sh`
**Tema:** borrar imágenes del cache local de Docker (`docker rmi`, `docker image prune`).

---

## 0. Generar el escenario

```bash
bash 02/inicial/scripts/02_borrar_imagen_cache.sh
```

El script ya deja `alpine:latest` descargada.

---

## 1. Verificar que la imagen está

```bash
docker images alpine:latest
```

Debe mostrar algo como:
```
REPOSITORY   TAG       IMAGE ID       CREATED        SIZE
alpine       latest    a1b2c3d4e5f6   2 weeks ago    7.8MB
```

---

## 2. Borrar por tag (la forma común)

```bash
docker rmi alpine:latest
```

Salida:
```
Untagged: alpine:latest
Untagged: alpine@sha256:...
Deleted: sha256:a1b2c3d4e5f6...
Deleted: sha256:...
```

- `Untagged` = se quita la etiqueta (tag) del repositorio local.
- `Deleted` = se borran las **capas** que ya no son referenciadas por ninguna otra imagen.

> Si otra imagen usa las mismas capas (p.ej. `mi-imagen:latest` basada en `alpine`), esas capas **no se borran** — Docker usa reference counting.

---

## 3. Verificar que se borró

```bash
docker images alpine:latest
# (salida vacía)
```

---

## 4. Volver a bajar (para probar que se re-descarga)

```bash
docker pull alpine:latest
docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
```

---

## 5. Borrar por IMAGE ID (forma alternativa)

A veces no tenés tag (imagen "dangling" o sin nombre):

```bash
# 1. Bajala de nuevo
docker pull alpine:latest

# 2. Averiguá el ID (solo el ID, sin tag)
docker images -q alpine:latest
# a1b2c3d4e5f6

# 3. Borrala por ID
docker rmi a1b2c3d4e5f6
```

> **Ojo:** Si la imagen tiene múltiples tags, `docker rmi <ID>` borra **todos** los tags que apuntan a ese ID.

---

## 6. Limpieza masiva: `docker image prune`

Borra **todas** las imágenes que no están referenciadas por ningún contenedor (dangling + sin tag):

```bash
docker image prune -f
```

- `-f` = force (no pregunta confirmación).
- Sin `-f` pide confirmación interactiva.

Para borrar **también** las imágenes que no usan ningún contenedor (aunque tengan tag):

```bash
docker image prune -a -f
```

> **Cuidado con `prune -a`**: borra imágenes que tengas guardadas "para después" si no tienen contenedor corriendo.

---

## Verificaciones

| # | Qué comprueba | Cómo |
|---|---|---|
| 1 | `docker rmi alpine:latest` borra el tag | `docker images alpine:latest -q` vacío |
| 2 | `docker pull` vuelve a descargar | `docker images alpine:latest -q` no vacío |
| 3 | Borrar por ID funciona | `docker rmi <ID>` + verificación |
| 4 | `docker image prune -f` no falla | exit code 0 |

---

## Errores frecuentes

1. **`Error response from daemon: conflict: unable to delete...`** → Hay un contenedor (aunque esté parado) usando la imagen. Borrá el contenedor primero: `docker rm <contenedor>`.
2. **`image is referenced in multiple repositories`** → La imagen tiene varios tags. Usá `docker rmi <ID>` para borrar todos, o borrá cada tag uno a uno.
3. **Borraste `alpine:latest` y ahora otros labs fallan** → `alpine` es imagen base común. En estos labs usamos cleanup que no la borra, pero en la práctica **no borres imágenes base** que usan otros proyectos.

---

## Limpieza

```bash
bash 02/inicial/cleanup/02_borrar_imagen_cache.cleanup.sh
```
