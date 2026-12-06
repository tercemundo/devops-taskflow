#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 04: docker save / load / export / import
# Módulo: 02_docker
#
# Uso:   bash soluciones/02_docker/04_lab_save_load_y_export_import.answers.sh
# Genera y borra SÓLO recursos con prefijo tf-lab- y el directorio del lab.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/02_docker/04_lab_save_load_y_export_import.sh"
WORK_DIR="/tmp/lab-docker-transfer"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"

if [[ ! -f "$WORK_DIR/app/Dockerfile" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — construir la imagen a transferir"
docker build -q -t tf-lab-app:1.0 -f app/Dockerfile app
docker run --rm tf-lab-app:1.0

step "Paso 2 — docker save (imagen completa: capas + config + historial)"
docker save tf-lab-app:1.0 -o tf-lab-app-1.0.tar
docker save tf-lab-app:1.0 | gzip > tf-lab-app-1.0.tar.gz
ls -lh tf-lab-app-1.0.tar tf-lab-app-1.0.tar.gz

step "Paso 3 — inspeccionar el archivo sin Docker"
tar -tf tf-lab-app-1.0.tar | sed -n '1,5p'
tar -xOf tf-lab-app-1.0.tar manifest.json | python3 -m json.tool | sed -n '1,20p'
sha256sum tf-lab-app-1.0.tar

step "Paso 4 — borrar la imagen del daemon"
docker rmi tf-lab-app:1.0 >/dev/null
if docker image inspect tf-lab-app:1.0 >/dev/null 2>&1; then
  echo "    AVISO: la imagen sigue presente"
else
  ok "la imagen ya no existe en el daemon"
fi

step "Paso 5 — docker load (restaurar)"
docker load -i tf-lab-app-1.0.tar
docker run --rm tf-lab-app:1.0

step "Paso 6 — export / import (sólo el filesystem, sin config)"
CID=$(docker create tf-lab-app:1.0)
docker export "$CID" | gzip > tf-lab-rootfs.tar.gz
docker rm "$CID" >/dev/null
docker import tf-lab-rootfs.tar.gz tf-lab-rootfs:1.0 >/dev/null
echo "imagen importada (CMD/ENV perdidos):"
docker inspect --format '  CMD={{.Config.Cmd}}' tf-lab-rootfs:1.0
docker inspect --format '  ENV={{.Config.Env}}' tf-lab-rootfs:1.0
ls -lh tf-lab-rootfs.tar.gz

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "existe el tar de la imagen"            '[[ -s tf-lab-app-1.0.tar ]]'
check "el tar es un tar válido con manifest"  'tar -tf tf-lab-app-1.0.tar | grep -q manifest.json'
check "existe la versión comprimida"          '[[ -s tf-lab-app-1.0.tar.gz ]]'
check "la imagen fue restaurada (load)"       'docker image inspect tf-lab-app:1.0 >/dev/null 2>&1'
check "la imagen arranca y muestra version"   'docker run --rm tf-lab-app:1.0 | grep "version=1.0.0" >/dev/null'
check "el tamaño comprimido es menor"         '[[ $(stat -c%s tf-lab-app-1.0.tar.gz) -lt $(stat -c%s tf-lab-app-1.0.tar) ]]'
check "el import NO conserva el CMD"           '! docker inspect --format "{{.Config.Cmd}}" tf-lab-rootfs:1.0 | grep greeting >/dev/null'
check "quedaron los recursos del lab"          'docker image inspect tf-lab-rootfs:1.0 >/dev/null 2>&1'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
