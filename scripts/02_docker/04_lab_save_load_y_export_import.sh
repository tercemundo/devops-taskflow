#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-transfer"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app"
cd "$WORK_DIR"

cat << 'EOF' > app/Dockerfile
FROM alpine:3.20
LABEL maintainer="alumno@taskflow.local" \
      tf.lab.ejercicio="04-save-load"
WORKDIR /opt/app
COPY greeting.sh /usr/local/bin/greeting
COPY version.txt /opt/app/version.txt
RUN chmod +x /usr/local/bin/greeting
CMD ["greeting"]
EOF

cat << 'EOF' > app/greeting.sh
#!/bin/sh
echo "TaskFlow: imagen transferible con save/load"
cat /opt/app/version.txt
EOF
chmod +x app/greeting.sh

printf 'version=1.0.0\nbuild=local\n' > app/version.txt

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (docker save / docker load / export / import):"
echo "1. Construye la imagen que vamos a transferir:"
echo "   docker build -t tf-lab-app:1.0 -f app/Dockerfile app"
echo "   docker run --rm tf-lab-app:1.0"
echo "2. Exportala a un archivo TAR (imagen COMPLETA: capas, config, historial):"
echo "   docker save tf-lab-app:1.0 -o $WORK_DIR/tf-lab-app-1.0.tar"
echo "   # o comprimida, que es como se transmite de verdad:"
echo "   docker save tf-lab-app:1.0 | gzip > $WORK_DIR/tf-lab-app-1.0.tar.gz"
echo "3. Inspeccioná el archivo sin Docker (es un tar con manifest.json):"
echo "   ls -lh $WORK_DIR/*.tar*"
echo "   tar -tf $WORK_DIR/tf-lab-app-1.0.tar | head"
echo "   sha256sum $WORK_DIR/tf-lab-app-1.0.tar"
echo "4. Borra la imagen del daemon y verificá que ya no existe:"
echo "   docker rmi tf-lab-app:1.0"
echo "   docker images | grep tf-lab-app || echo 'imagen borrada'"
echo "5. Restaurala desde el archivo:"
echo "   docker load -i $WORK_DIR/tf-lab-app-1.0.tar"
echo "   docker run --rm tf-lab-app:1.0"
echo "6. Compará con el ciclo de un CONTENEDOR (export/import = sólo el fs):"
echo "   docker create --name tf-lab-c1 tf-lab-app:1.0"
echo "   docker export tf-lab-c1 | gzip > $WORK_DIR/tf-lab-rootfs.tar.gz"
echo "   docker rm tf-lab-c1"
echo "   docker import $WORK_DIR/tf-lab-rootfs.tar.gz tf-lab-rootfs:1.0"
echo "   docker inspect --format 'CMD={{.Config.Cmd}}  ENV={{.Config.Env}}' tf-lab-rootfs:1.0"
echo "   # se pierden CMD, ENV, EXPOSE y LABEL: por eso se usa export/import sólo para fs"
echo "7. Transferencia 'offline' real (ej.: a otra máquina):"
echo "   scp $WORK_DIR/tf-lab-app-1.0.tar.gz otra-maquina:/tmp/ && ssh otra-maquina 'docker load -i /tmp/tf-lab-app-1.0.tar.gz'"
echo "================================================================="
