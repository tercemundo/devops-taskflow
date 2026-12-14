# Solución — `01_buscar_bajar_medir_imagen.sh`

**Script generador:** `02/inicial/scripts/01_buscar_bajar_medir_imagen.sh`
**Tema:** buscar en Docker Hub, descargar (`pull`), medir tamaño, y probar.

---

## 0. Generar el escenario

```bash
bash 02/inicial/scripts/01_buscar_bajar_medir_imagen.sh
```

---

## 1. Buscar una imagen en Docker Hub

```bash
docker search alpine --limit 5
```

| Columna | Qué muestra |
|---|---|
| NAME | Nombre de la imagen |
| DESCRIPTION | Descripción corta |
| STARS | Popularidad (estrellas) |
| OFFICIAL | `[OK]` si es imagen oficial |
| AUTOMATED | `[OK]` si es build automático |

> **Tip:** `docker search` consulta el índice público. Para búsquedas más ricas, usá la web https://hub.docker.com.

---

## 2. Bajar (pull) la imagen

```bash
docker pull alpine:latest
```

Salida típica:
```
latest: Pulling from library/alpine
a1b2c3d4e5f6: Pull complete
Digest: sha256:...
Status: Downloaded newer image for alpine:latest
docker.io/library/alpine:latest
```

- `alpine:latest` = **repositorio:tag**. Si omitís el tag, Docker asume `:latest`.
- Cada línea `xx: Pull complete` es una **capa** (layer) descargada.
- El `Digest` (sha256) identifica **exactamente** esa versión de la imagen.

---

## 3. Medir el tamaño

**Formato legible (human-readable):**
```bash
docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
# alpine:latest 7.8MB
```

**Tamaño exacto en bytes (para scripts):**
```bash
docker image inspect alpine:latest --format '{{.Size}}'
# 7812345
```

> **Ojo:** `docker images` muestra el **tamaño virtual** (suma de capas únicas). Si tenés varias imágenes que comparten capas, el espacio real en disco es menor.

---

## 4. Probar que funciona

```bash
docker run --rm alpine:latest echo "hola desde alpine"
# hola desde alpine
```

- `--rm` = borra el contenedor al terminar (no queda basura).
- `alpine` trae `sh`, `echo`, `ls`, `cat`, etc. (muy liviana: ~8 MB).

---

## 5. Comparar con busybox (opcional)

```bash
docker pull busybox:latest
docker images busybox:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
# busybox:latest 1.2MB
```

`busybox` es aún más chica (~1 MB) pero tiene menos herramientas.

---

## Verificaciones

| # | Qué comprueba | Cómo |
|---|---|---|
| 1 | `docker search` devuelve resultados | `docker search alpine --limit 1` |
| 2 | `docker pull` descarga sin error | exit code 0 |
| 3 | Imagen aparece en `docker images` | `docker images alpine:latest -q` no vacío |
| 4 | Tamaño > 0 | `docker image inspect alpine:latest --format '{{.Size}}'` > 0 |
| 5 | `docker run` ejecuta comando | `docker run --rm alpine echo test` imprime "test" |

---

## Errores frecuentes

1. **`Error response from daemon: pull access denied`** → La imagen no existe o es privada. Verificá el nombre en Docker Hub.
2. **`manifest unknown`** → El tag no existe (p.ej. `alpine:3.20` sí existe, `alpine:latest` siempre existe).
3. **Tamaño 0 en `docker images`** → La imagen no se bajó bien; volvé a hacer `pull`.

---

## Limpieza

```bash
bash 02/inicial/cleanup/01_buscar_bajar_medir_imagen.cleanup.sh
```
