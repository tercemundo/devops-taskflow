# Solución — `04_lab_save_load_y_export_import.sh`

**Script generador:** `02/scripts/04_lab_save_load_y_export_import.sh`
**Escenario creado en:** `/tmp/lab-docker-transfer`
**Respuesta ejecutable:** `02/soluciones/04_lab_save_load_y_export_import.answers.sh`
**Tema:** `docker save` / `docker load` para transferir imágenes sin registry, y la diferencia con `docker export` / `docker import` (filesystem de un contenedor).

---

## 1. Construir la imagen a transferir

```bash
bash 02/scripts/04_lab_save_load_y_export_import.sh
cd /tmp/lab-docker-transfer
docker build -t tf-lab-app:1.0 -f app/Dockerfile app
docker run --rm tf-lab-app:1.0
```

---

## 2. `docker save`: imagen completa a un TAR

```bash
docker save tf-lab-app:1.0 -o tf-lab-app-1.0.tar
docker save tf-lab-app:1.0 | gzip > tf-lab-app-1.0.tar.gz
ls -lh tf-lab-app-1.0.tar*
```

`save` empaqueta **capas + configuración + historial + tags**: es lo que hay que usar
para mover una imagen a una máquina sin acceso a un registry (entornos *air-gapped*).

Inspección sin Docker (es un tar estándar con `manifest.json`):

```bash
tar -tf tf-lab-app-1.0.tar | sed -n '1,5p'
tar -xOf tf-lab-app-1.0.tar manifest.json | python3 -m json.tool
sha256sum tf-lab-app-1.0.tar        # integridad antes de copiarla
```

---

## 3. Borrar y restaurar con `docker load`

```bash
docker rmi tf-lab-app:1.0
docker image inspect tf-lab-app:1.0    # falla: ya no existe
docker load -i tf-lab-app-1.0.tar
docker run --rm tf-lab-app:1.0         # vuelve a funcionar, con su CMD y tags
```

Transferencia real a otra máquina:

```bash
scp tf-lab-app-1.0.tar.gz otra-maquina:/tmp/
ssh otra-maquina 'docker load -i /tmp/tf-lab-app-1.0.tar.gz'
```

---

## 4. `export` / `import`: sólo el filesystem de un contenedor

```bash
CID=$(docker create tf-lab-app:1.0)
docker export "$CID" | gzip > tf-lab-rootfs.tar.gz
docker rm "$CID"
docker import tf-lab-rootfs.tar.gz tf-lab-rootfs:1.0
docker inspect --format 'CMD={{.Config.Cmd}}  ENV={{.Config.Env}}' tf-lab-rootfs:1.0
```

> **Clave:** `import` genera una imagen de **una sola capa** y **pierde** `CMD`,
> `ENTRYPOINT`, `ENV`, `EXPOSE`, `LABEL`, `USER`, `HEALTHCHECK` y el historial.
> Sirve para migrar el contenido de un contenedor, no para distribuir una app.

| Operación | Origen | Conserva config/historial | Uso típico |
|---|---|---|---|
| `save` / `load` | imagen | sí (capas, tags, CMD, ENV…) | mover imágenes sin registry |
| `export` / `import` | contenedor | no (sólo rootfs) | snapshot/migración de un filesystem |

---

## 5. Verificación automática

```bash
bash 02/soluciones/04_lab_save_load_y_export_import.answers.sh
```

Comprueba: el TAR existe y contiene `manifest.json`, la imagen se restaura y arranca,
el `.tar.gz` pesa menos que el `.tar`, y la imagen importada perdió el `CMD`.

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/04_lab_save_load_y_export_import.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 04_lab_save_load_y_export_import
```

## 6. Limpieza

```bash
bash 02/cleanup/04_lab_save_load_y_export_import.cleanup.sh
```
