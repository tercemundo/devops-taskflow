#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 09: Java/Maven, pom.xml, Spring Boot, JUnit 5
# Local por defecto: mvn test, build multi-stage, smoke.
# Live opt-in: RUN_GITEA_LIVE=1 publica y descarga tag único en registry local.
# ============================================================================
set -euo pipefail
set +x

# Configura Java 21 y Maven 3.9.9 locales si no están en PATH
export JAVA_HOME="${JAVA_HOME:-/tmp/jdk-21.0.5+11}"
export PATH="/tmp/apache-maven-3.9.9/bin:$JAVA_HOME/bin:$PATH"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/09_lab_java_maven.sh"
WORK_DIR="/tmp/lab-cicd-java-maven"
WORKFLOW="$WORK_DIR/.gitea/workflows/java-maven.yml"
OWNER="09_lab_java_maven"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
LOCAL_IMAGE="java-maven:local"
CONTAINER="tf-cicd-maven-smoke"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
LOGGED_IN=0

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$RUN_GITEA_LIVE" == "0" || "$RUN_GITEA_LIVE" == "1" ]] \
  || die "RUN_GITEA_LIVE debe valer 0 o 1"
for command_name in mvn java docker; do
  command -v "$command_name" >/dev/null 2>&1 \
    || die "$command_name no está instalado o no está en PATH"
done

load_gitea_runtime() {
  [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] \
    || die "RUN_GITEA_LIVE=1 requiere el archivo legible $RUNTIME_ENV; no se hizo login ni push"
  set -a
  source "$RUNTIME_ENV"
  set +a
  local name
  for name in \
    GITEA_ADMIN_USER GITEA_ADMIN_PASSWORD GITEA_TOKEN \
    GITEA_LOCAL_URL GITEA_INSTANCE_URL GITEA_REGISTRY_HOST \
    GITEA_REGISTRY_INTERNAL GITEA_REPO_OWNER; do
    [[ -n "${!name:-}" ]] || die "falta $name en $RUNTIME_ENV"
  done
  [[ "$GITEA_LOCAL_URL" == "http://localhost:3000" ]] \
    || die "GITEA_LOCAL_URL debe ser http://localhost:3000"
  [[ "$GITEA_INSTANCE_URL" == "http://gitea:3000" ]] \
    || die "GITEA_INSTANCE_URL debe ser http://gitea:3000"
  [[ "$GITEA_REGISTRY_HOST" == "localhost:5000" ]] \
    || die "GITEA_REGISTRY_HOST debe ser localhost:5000"
  [[ "$GITEA_REGISTRY_INTERNAL" == "gitea:3000" ]] \
    || die "GITEA_REGISTRY_INTERNAL debe ser gitea:3000"
  [[ "$GITEA_REPO_OWNER" == "taskflow" ]] \
    || die "GITEA_REPO_OWNER debe ser taskflow"
}

if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  step "Paso 0 — cargar y validar el runtime local sin revelar secretos"
  load_gitea_runtime
  ok "runtime completo y registry limitado a localhost:5000/taskflow"
fi

if [[ ! -f "$WORK_DIR/Dockerfile" || ! -f "$WORKFLOW" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  bash "$SETUP" >/dev/null
fi
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] \
  || die "WORK_DIR debe ser un directorio real: $WORK_DIR"
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de propiedad de este lab"
cd "$WORK_DIR"

export DOCKER_CONFIG="$WORK_DIR/.docker-config"
[[ ! -L "$DOCKER_CONFIG" ]] || die "DOCKER_CONFIG no puede ser un enlace simbólico"
mkdir -p "$DOCKER_CONFIG"
chmod 0700 "$DOCKER_CONFIG"

cleanup_smoke() {
  local actual_owner=""
  if docker container inspect "$CONTAINER" >/dev/null 2>&1; then
    actual_owner="$(docker container inspect "$CONTAINER" \
      --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)"
    if [[ "$actual_owner" == "$OWNER" ]]; then
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
    fi
  fi
}

logout_registry() {
  if [[ "$LOGGED_IN" == "1" ]]; then
    docker logout "${GITEA_REGISTRY_HOST:-localhost:5000}" >/dev/null 2>&1 || true
    LOGGED_IN=0
  fi
}

cleanup_on_exit() {
  cleanup_smoke
  logout_registry
}
trap cleanup_on_exit EXIT

step "Paso 1 — ejecutar pruebas con Maven (JUnit 5 + MockMvc + Spring Boot Test)"
mvn -B test
UNIT_OK=1
ok "mvn test (JUnit 5 + Spring Boot Test + MockMvc) completado"

step "Paso 2 — checks del workflow Gitea: Maven, setup-java, builtin:checkout, pom.xml"
python3 - "$WORKFLOW" <<'PY'
from pathlib import Path
import re
import sys

text = Path(sys.argv[1]).read_text(encoding="utf-8")
required = [
    "on:\n  push:\n  pull_request:\n  workflow_dispatch:",
    "permissions:\n  contents: read",
    "uses: builtin:checkout",
    "uses: actions/setup-java@v4",
    "distribution: 'temurin'",
    "java-version: '21'",
    "cache: 'maven'",
    "mvn -B test",
    "docker build --tag",
    "curl -sf",
    "/healthz",
    "REGISTRY_USERNAME: ${{ secrets.REGISTRY_USERNAME }}",
    "REGISTRY_TOKEN: ${{ secrets.REGISTRY_TOKEN }}",
    "--password-stdin",
    "docker push \"$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA\"",
    "gitea.event_name == 'push' && gitea.ref == 'refs/heads/main'",
    "gitea.event_name == 'workflow_dispatch'",
]
for fragment in required:
    if fragment not in text:
        raise SystemExit(f"ERROR: falta configuración requerida: {fragment}")
uses = re.findall(r"^\s*uses:\s*(\S+)\s*$", text, re.M)
allowed = {"builtin:checkout", "actions/setup-java@v4"}
if not set(uses).issubset(allowed):
    raise SystemExit(f"ERROR: uses no permitidos: {uses}")
for forbidden in (
    "secrets.GITEA_TOKEN", "secrets.GITHUB_TOKEN", "docker/login-action",
    "docker/build-push-action", "docker push --all-tags", ":latest",
):
    if forbidden in text:
        raise SystemExit(f"ERROR: configuración prohibida en este lab: {forbidden}")
print("  mvn test (JUnit 5 + MockMvc), Maven builder, JRE 21")
print("  Push opt-in a localhost:5000/taskflow")
PY
STATIC_OK=1

step "Paso 3 — prevalidación del daemon y guardas de propiedad"
docker info >/dev/null 2>&1 || die "el daemon de Docker no está disponible"
if docker image inspect "$LOCAL_IMAGE" >/dev/null 2>&1; then
  IMAGE_OWNER="$(docker image inspect "$LOCAL_IMAGE" \
    --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)"
  [[ "$IMAGE_OWNER" == "$OWNER" ]] \
    || die "$LOCAL_IMAGE ya existe sin la etiqueta de este lab; no se sobrescribe"
fi
if docker container inspect "$CONTAINER" >/dev/null 2>&1; then
  CONTAINER_OWNER="$(docker container inspect "$CONTAINER" \
    --format '{{index .Config.Labels "taskflow.lab"}}' 2>/dev/null || true)"
  [[ "$CONTAINER_OWNER" == "$OWNER" ]] \
    || die "$CONTAINER ya existe y no pertenece al lab; no se reemplaza"
  cleanup_smoke
fi
if [[ "$RUN_GITEA_LIVE" == "0" ]]; then
  echo "  Modo local: gitea.env, auth y red Gitea no son necesarios; push prohibido."
fi

step "Paso 4 — docker build multi-stage (Maven builder -> JRE) y verificación no root"
docker build --tag "$LOCAL_IMAGE" .
BUILD_OK=1
IMAGE_USER="$(docker image inspect "$LOCAL_IMAGE" --format '{{.Config.User}}')"
[[ "$IMAGE_USER" == "10001:10001" ]] \
  || die "la imagen corre como '$IMAGE_USER' en vez de 10001:10001"
NONROOT_OK=1
ok "imagen $LOCAL_IMAGE construida con USER $IMAGE_USER (multi-stage Maven->JRE)"

run_smoke() {
  local image="$1" healthy=0 attempt
  cleanup_smoke
  docker run -d \
    --name "$CONTAINER" \
    --label "taskflow.lab=$OWNER" \
    -p 8080:8080 \
    "$image" >/dev/null
  for (( attempt = 1; attempt <= 60; attempt++ )); do
    if curl -sf "http://127.0.0.1:8080/healthz" | grep -q '"status":"ok"'; then
      healthy=1
      break
    fi
    sleep 2
  done
  if [[ "$healthy" != "1" ]]; then
    docker logs --tail 100 "$CONTAINER" >&2 || true
    die "el contenedor $CONTAINER no respondió correctamente en /healthz (puerto 8080)"
  fi
  # Verifica endpoint suma
  if ! curl -sf -X POST "http://127.0.0.1:8080/suma" \
       -H "Content-Type: application/json" \
       -d '{"a": 2.5, "b": 3.1}' | grep -q '"resultado":5.6'; then
    die "Endpoint /suma no funciona correctamente"
  fi
  # Verifica endpoint resta
  if ! curl -sf -X POST "http://127.0.0.1:8080/resta" \
       -H "Content-Type: application/json" \
       -d '{"a": 10, "b": 4}' | grep -q '"resultado":6'; then
    die "Endpoint /resta no funciona correctamente"
  fi
  cleanup_smoke
  ok "smoke test completo: healthz, suma, resta OK para $image"
}

step "Paso 5 — contenedor propio y smoke test funcional (puerto 8080)"
run_smoke "$LOCAL_IMAGE"
SMOKE_OK=1

step "Paso 6 — push y pull live estrictamente opt-in (RUN_GITEA_LIVE=1)"
PUSH_OK=0
PULL_OK=0
PULLED_SMOKE_OK=0
if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  UNIQUE_TAG="lab-$(date -u +%Y%m%dT%H%M%SZ)-$$"
  REMOTE_IMAGE="$GITEA_REGISTRY_HOST/$GITEA_REPO_OWNER/java-maven-calculadora:$UNIQUE_TAG"
  docker tag "$LOCAL_IMAGE" "$REMOTE_IMAGE"
  printf '%s\n' "$REMOTE_IMAGE" >> "$WORK_DIR/.live-images"
  echo "  Publicando un único tag explícito en el registry local: $REMOTE_IMAGE"
  printf '%s' "$GITEA_TOKEN" | docker login "$GITEA_REGISTRY_HOST" \
    --username "$GITEA_ADMIN_USER" --password-stdin
  LOGGED_IN=1
  docker push "$REMOTE_IMAGE"
  PUSH_OK=1

  docker rmi "$REMOTE_IMAGE" >/dev/null
  docker pull "$REMOTE_IMAGE"
  PULL_OK=1
  run_smoke "$REMOTE_IMAGE"
  PULLED_SMOKE_OK=1
  logout_registry
  ok "tag único publicado, descargado y probado; artefacto registry conservado"
  echo "  Referencia no secreta registrada en $WORK_DIR/.live-images"
else
  echo "  Omitido: no se leyó gitea.env ni se ejecutó login, tag remoto, push o pull."
fi

step "Verificaciones"
fail=0
check_eq() {
  local description="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$description"
  else
    printf '    \033[31mFALLA:\033[0m %s (esperado=%s, actual=%s)\n' \
      "$description" "$expected" "$actual"
    fail=1
  fi
}

check_eq "mvn test (JUnit 5 + MockMvc) finalizado correctamente" "$UNIT_OK" "1"
check_eq "workflow Gitea, Maven, setup-java válidos" "$STATIC_OK" "1"
check_eq "docker build multi-stage (Maven builder -> JRE) completado" "$BUILD_OK" "1"
check_eq "la imagen no ejecuta como root" "$NONROOT_OK" "1"
check_eq "smoke test funcional superado (puerto 8080)" "$SMOKE_OK" "1"
check_eq "el contenedor de smoke fue eliminado" \
  "$([[ "$(docker ps -aq --filter name=^/${CONTAINER}$)" == "" ]] && echo 1 || echo 0)" "1"
if [[ "$RUN_GITEA_LIVE" == "1" ]]; then
  check_eq "push del tag único completado" "$PUSH_OK" "1"
  check_eq "pull del tag único completado" "$PULL_OK" "1"
  check_eq "smoke test de la imagen descargada superado" "$PULLED_SMOKE_OK" "1"
  check_eq "logout de la Docker config aislada completado" "$LOGGED_IN" "0"
fi

echo
if (( fail == 0 )); then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit "$fail"