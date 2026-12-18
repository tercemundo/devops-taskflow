MÓDULO 02 · DOCKER & COMPOSE

docker save / docker load / export / import
Desafío · 04_lab_save_load_y_export_import

Objetivo
Resolver el ejercicio docker save / docker load / export / import del módulo 02. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-transfer

Imágenes

alpine:3.20, tf-lab-app:1.0

Consigna
1. Construye la imagen que vamos a transferir: docker build -t tf-lab-app:1.0 -f app/Dockerfile app
docker run --rm tf-lab-app:1.0
2. Exportala a un archivo TAR (imagen COMPLETA: capas, config, historial): docker save tf-labapp:1.0 -o /tmp/lab-docker-transfer/tf-lab-app-1.0.tar # o comprimida, que es como se transmite
de verdad: docker save tf-lab-app:1.0 | gzip > /tmp/lab-docker-transfer/tf-lab-app-1.0.tar.gz
3. Inspeccioná el archivo sin Docker (es un tar con manifest.json): ls -lh /tmp/lab-dockertransfer/*.tar* tar -tf /tmp/lab-docker-transfer/tf-lab-app-1.0.tar | head sha256sum /tmp/lab-dockertransfer/tf-lab-app-1.0.tar
4. Borra la imagen del daemon y verificá que ya no existe: docker rmi tf-lab-app:1.0 docker images
| grep tf-lab-app || echo 'imagen borrada'
5. Restaurala desde el archivo: docker load -i /tmp/lab-docker-transfer/tf-lab-app-1.0.tar docker run
--rm tf-lab-app:1.0
6. Compará con el ciclo de un CONTENEDOR (export/import = sólo el fs): docker create --name tflab-c1 tf-lab-app:1.0 docker export tf-lab-c1 | gzip > /tmp/lab-docker-transfer/tf-lab-rootfs.tar.gz
docker rm tf-lab-c1 docker import /tmp/lab-docker-transfer/tf-lab-rootfs.tar.gz tf-lab-rootfs:1.0
docker inspect --format 'CMD={{.Config.Cmd}} ENV={{.Config.Env}}' tf-lab-rootfs:1.0 # se
pierden CMD, ENV, EXPOSE y LABEL: por eso se usa export/import sólo para fs
7. Transferencia 'offline' real (ej.: a otra máquina): scp /tmp/lab-docker-transfer/tf-lab-app1.0.tar.gz otra-maquina:/tmp/ && ssh otra-maquina 'docker load -i /tmp/tf-lab-app-1.0.tar.gz'
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Construir la imagen a transferir
bash 02/scripts/04_lab_save_load_y_export_import.sh
cd /tmp/lab-docker-transfer
docker build -t tf-lab-app:1.0 -f app/Dockerfile app
docker run --rm tf-lab-app:1.0

`docker save`: imagen completa a un TAR
docker save tf-lab-app:1.0 -o tf-lab-app-1.0.tar
docker save tf-lab-app:1.0 | gzip > tf-lab-app-1.0.tar.gz
ls -lh tf-lab-app-1.0.tar*

save empaqueta capas + configuración + historial + tags: es lo que hay que usar para mover

una imagen a una máquina sin acceso a un registry (entornos air-gapped).
Inspección sin Docker (es un tar estándar con manifest.json ):
tar -tf tf-lab-app-1.0.tar | sed -n '1,5p'
tar -xOf tf-lab-app-1.0.tar manifest.json | python3 -m json.tool
sha256sum tf-lab-app-1.0.tar
# integridad antes de copiarla

Borrar y restaurar con `docker load`
docker rmi tf-lab-app:1.0
docker image inspect tf-lab-app:1.0
docker load -i tf-lab-app-1.0.tar
docker run --rm tf-lab-app:1.0

# falla: ya no existe
# vuelve a funcionar, con su CMD y tags

Transferencia real a otra máquina:
scp tf-lab-app-1.0.tar.gz otra-maquina:/tmp/
ssh otra-maquina 'docker load -i /tmp/tf-lab-app-1.0.tar.gz'

`export` / `import`: sólo el filesystem de un contenedor
CID=$(docker create tf-lab-app:1.0)
docker export "$CID" | gzip > tf-lab-rootfs.tar.gz
docker rm "$CID"
docker import tf-lab-rootfs.tar.gz tf-lab-rootfs:1.0
docker inspect --format 'CMD={{.Config.Cmd}} ENV={{.Config.Env}}' tf-lab-rootfs:1.0

Clave: import genera una imagen de una sola capa y pierde CMD ,
ENTRYPOINT , ENV , EXPOSE , LABEL , USER , HEALTHCHECK y el historial.

Sirve para migrar el contenido de un contenedor, no para distribuir una app.

OperaciónOrigenConserva config/historialUso típico save / load imagensí (capas, tags, CMD,
ENV…)mover imágenes sin registry export / import contenedorno (sólo rootfs)snapshot/migración
de un filesystem

Verificación automática
bash 02/soluciones/04_lab_save_load_y_export_import.answers.sh

Comprueba: el TAR existe y contiene manifest.json , la imagen se restaura y arranca, el .tar.gz
pesa menos que el .tar , y la imagen importada perdió el CMD .

devops-taskflow · módulo 02 · 04_lab_save_load_y_export_import

