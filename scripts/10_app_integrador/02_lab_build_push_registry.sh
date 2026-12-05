#!/usr/bin/env bash
# ============================================================================
# LAB 02 — Build de imágenes y push al registry local con tag inmutable
# Módulo: 10_app_integrador
#
# Genera en /tmp/lab-app-build:
#   . build-push.sh: construye las 3 imágenes y las publica con tag por SHA
#   . Dockerfile.* copias para inspeccionar (el build usa los del repo)
#   . un script inspect.sh que muestra labels, tamaño y digest de cada imagen
#
# NO hace push: eso lo hace la answers (o el alumno). NO toca el clúster.
# Requiere el registry del módulo 06 en 127.0.0.1:5000.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-app-build"
EXPECTED_WORK_DIR="/tmp/lab-app-build"
OWNER="02_lab_build_push_registry"
REPO="/home/devops/devops-taskflow"
REGISTRY="127.0.0.1:5000"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR existe sin marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

step "Verificar docker y el registry local"
command -v docker >/dev/null 2>&1 || die "falta docker"
curl -s -m 3 "http://$REGISTRY/v2/" >/dev/null 2>&1 \
  || die "el registry en $REGISTRY no responde (¿stack del módulo 06 levantado?)"
echo "  docker:   $(docker --version)"
echo "  registry: $(curl -s -m 3 "http://$REGISTRY/v2/_catalog")"

step "Verificar los Dockerfiles del repo"
for svc in backend-api audit-worker frontend; do
  [[ -f "$REPO/app/$svc/Dockerfile" ]] || die "falta app/$svc/Dockerfile"
done
echo "  los 3 Dockerfiles existen"

step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"

# Copias de sólo lectura de los Dockerfiles para inspeccionar en el lab.
for svc in backend-api audit-worker frontend; do
  cp -f "$REPO/app/$svc/Dockerfile" "$WORK_DIR/Dockerfile.$svc"
done

step "Escribir build-push.sh (tag por SHA, nunca 'latest')"
cat <<'EOS' > "$WORK_DIR/build-push.sh"
#!/usr/bin/env bash
# Construye las tres imágenes con un tag inmutable y las publica en el registry
# local. El tag por SHA permite saber exactamente qué commit corre en el
# clúster; 'latest' no lo permite (dos 'latest' distintos no se distinguen).
set -euo pipefail
REPO="${REPO:-/home/devops/devops-taskflow}"
REGISTRY="${REGISTRY:-127.0.0.1:5000}"
# Tag por defecto: el SHA corto del repo. Se puede fijar con TAG=...
TAG="${TAG:-$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo manual)}"

echo "Construyendo con TAG=$TAG"
docker build -t "$REGISTRY/taskflow-api:$TAG"   "$REPO/app/backend-api"
docker build -t "$REGISTRY/taskflow-audit:$TAG" "$REPO/app/audit-worker"
docker build -t "$REGISTRY/taskflow-web:$TAG"   "$REPO/app/frontend"

echo "Publicando en $REGISTRY"
docker push "$REGISTRY/taskflow-api:$TAG"
docker push "$REGISTRY/taskflow-audit:$TAG"
docker push "$REGISTRY/taskflow-web:$TAG"

echo "OK: imágenes publicadas con tag $TAG"
EOS
chmod 0750 "$WORK_DIR/build-push.sh"

step "Escribir inspect.sh (digest, tamaño y capas)"
cat <<'EOS' > "$WORK_DIR/inspect.sh"
#!/usr/bin/env bash
# Muestra, para cada imagen, el digest que el clúster va a bajar y su tamaño.
# El digest es la identidad real de la imagen: un tag puede repuntarse, un
# digest no.
set -euo pipefail
REGISTRY="${REGISTRY:-127.0.0.1:5000}"
TAG="${TAG:-1.0.0}"

printf '%-32s %-12s %s\n' "IMAGEN" "TAMAÑO" "DIGEST"
for repo in taskflow-api taskflow-audit taskflow-web; do
  ref="$REGISTRY/$repo:$TAG"
  if ! docker image inspect "$ref" >/dev/null 2>&1; then
    printf '%-32s %-12s %s\n' "$ref" "-" "(no construida)"
    continue
  fi
  size="$(docker image inspect "$ref" --format '{{.Size}}' | awk '{printf "%.0fMB", $1/1024/1024}')"
  digest="$(docker image inspect "$ref" --format '{{range .RepoDigests}}{{.}}{{"\n"}}{{end}}' | head -1)"
  printf '%-32s %-12s %s\n' "$repo:$TAG" "$size" "${digest:-<sin digest: falta push>}"
done
EOS
chmod 0750 "$WORK_DIR/inspect.sh"

cat <<EOF

=================================================================
LAB 02 (BUILD/PUSH) LISTO EN: $WORK_DIR
Registry: $REGISTRY

CONSIGNA:
1. Construir y publicar con tag por SHA:
   $WORK_DIR/build-push.sh

2. Ver el digest y tamaño de cada imagen:
   TAG=\$(git -C $REPO rev-parse --short HEAD) $WORK_DIR/inspect.sh

3. Comprobar en el registry (sin docker):
   curl -s http://$REGISTRY/v2/taskflow-api/tags/list
   curl -s -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \\
     http://$REGISTRY/v2/taskflow-api/manifests/<TAG>

4. Validación completa:
   bash $REPO/soluciones/10_app_integrador/02_lab_build_push_registry.answers.sh

Cleanup:
   APP_CLEANUP_CONFIRM=$WORK_DIR \\
     bash $REPO/cleanup/10_app_integrador/02_lab_build_push_registry.cleanup.sh
=================================================================
EOF
