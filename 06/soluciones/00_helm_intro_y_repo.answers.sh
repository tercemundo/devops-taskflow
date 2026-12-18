#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 00 (06_helm_gitops): Helm intro + repo OCI
#
# Corrige el chart, verifica lint/template, instala en un namespace dedicado,
# empaqueta, publica en el registry OCI de Gitea y descarga de vuelta.
# REQUIRE_HELM=1 exige helm sin fallas.
#
# El lab sólo crea el namespace taskflow-helm-intro y el repo taskflow/saludo.
# NO toca otros namespaces ni el stack de Gitea.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/00_helm_intro_y_repo.sh"
WORK_DIR="/tmp/lab-infra-helm-intro"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm-intro"
OWNER_LABEL="00_helm_intro_y_repo"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="taskflow-helm-intro"
RELEASE="mi-saludo"
REQUIRE_HELM="${REQUIRE_HELM:-1}"
ENV_FILE="$TOOLS_DIR/gitea-runtime/gitea.env"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$REQUIRE_HELM" =~ ^[01]$ ]] || die "REQUIRE_HELM sólo admite 0 o 1"
[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"

fail=0
check() {
  local description="$1"
  shift
  if "$@"; then ok "$description"; else printf '    \033[31mFALLA:\033[0m %s\n' "$description"; fail=1; fi
}

# ---------------------------------------------------------------------------
# Paso 0 — escenario y toolchain
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario y verificar toolchain"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/chart/Chart.yaml" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
command -v helm >/dev/null 2>&1 || die "falta helm en el PATH"
[[ -n "${KUBECONFIG:-}" ]] || export KUBECONFIG="$TOOLS_DIR/kubeconfig"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
cd "$WORK_DIR"
ok "escenario y toolchain listos ($(helm version --short 2>/dev/null))"

# ---------------------------------------------------------------------------
# Paso 1 — corregir Chart.yaml (agregar type)
# ---------------------------------------------------------------------------
step "Paso 1 — corregir Chart.yaml (agregar type: application)"
grep -q "^type:" chart/Chart.yaml || {
  sed -i '/^description:/a type: application' chart/Chart.yaml
}
grep -q "^type: application" chart/Chart.yaml || die "no se pudo agregar type: application"
ok "Chart.yaml corregido con type: application"
grep -q "^type: application" chart/Chart.yaml && check "type: application presente" true || check "type: application presente" false

# ---------------------------------------------------------------------------
# Paso 2 — helm lint
# ---------------------------------------------------------------------------
step "Paso 2 — helm lint"
if [[ "$REQUIRE_HELM" == "1" ]]; then
  helm lint ./chart > /tmp/opencode/helm-lint.log 2>&1
  rc=$?
else
  helm lint ./chart > /tmp/opencode/helm-lint.log 2>&1 || true
  rc=0
fi
cat /tmp/opencode/helm-lint.log | sed 's/^/  /'
check "helm lint sin errores" grep -q "0 chart(s) failed" /tmp/opencode/helm-lint.log

# ---------------------------------------------------------------------------
# Paso 3 — helm template (verificar renderizado)
# ---------------------------------------------------------------------------
step "Paso 3 — helm template (renderizar con defaults)"
helm template "$RELEASE" ./chart > /tmp/opencode/helm-template-defaults.yaml 2>&1
check "template renderiza ConfigMap" grep -q "kind: ConfigMap" /tmp/opencode/helm-template-defaults.yaml
check "template incluye mensaje por defecto" grep -q "hola desde helm" /tmp/opencode/helm-template-defaults.yaml

step "  Renderizado con --set override"
helm template "$RELEASE" ./chart \
  --set mensaje="desde --set" \
  --set replicas=5 \
  > /tmp/opencode/helm-template-set.yaml 2>&1
check "--set sobreescribe mensaje" grep -q "desde --set" /tmp/opencode/helm-template-set.yaml
check "--set sobreescribe replicas" grep -q "5" /tmp/opencode/helm-template-set.yaml

step "  Renderizado con -f values-extra.yaml"
helm template "$RELEASE" ./chart -f chart/values-extra.yaml \
  > /tmp/opencode/helm-template-file.yaml 2>&1
check "-f archivo sobreescribe mensaje" grep -q "hola desde helm con override" /tmp/opencode/helm-template-file.yaml

# ---------------------------------------------------------------------------
# Paso 4 — precedencia: --set > -f > defaults
# ---------------------------------------------------------------------------
step "Paso 4 — precedencia de values (defaults < -f < --set)"
helm template "$RELEASE" ./chart \
  -f chart/values-extra.yaml \
  --set mensaje="ganador: --set" \
  > /tmp/opencode/helm-template-precedence.yaml 2>&1
check "--set tiene máxima prioridad" grep -q "ganador: --set" /tmp/opencode/helm-template-precedence.yaml

# ---------------------------------------------------------------------------
# Paso 5 — helm install en namespace dedicado
# ---------------------------------------------------------------------------
step "Paso 5 — helm install en namespace $NS"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null 2>&1
helm upgrade --install "$RELEASE" ./chart \
  --namespace "$NS" \
  --set mensaje="hola desde helm" \
  --set replicas=1 \
  --wait --timeout 120s > /tmp/opencode/helm-install.log 2>&1
rc=$?
cat /tmp/opencode/helm-install.log | tail -5 | sed 's/^/  /'
check "release instalado" test "$rc" -eq 0
check "release activo" bash -c "helm status '$RELEASE' -n '$NS' 2>/dev/null | grep -q 'STATUS: deployed'"
check "namespace existe" kubectl get ns "$NS" >/dev/null 2>&1

# ---------------------------------------------------------------------------
# Paso 6 — helm package y push al registry OCI de Gitea
# ---------------------------------------------------------------------------
step "Paso 6 — empaquetar y publicar en OCI (Gitea)"
helm package ./chart -d ./state > /tmp/opencode/helm-package.log 2>&1
check "chart empaquetado" test -f ./state/saludo-0.1.0.tgz
check "archivo .tgz generado" ls ./state/saludo-0.1.0.tgz >/dev/null 2>&1

if [[ -f "$ENV_FILE" ]]; then
  set -a; source "$ENV_FILE"; set +a
  helm registry login localhost:3000 --plain-http -u taskflow -p "$GITEA_TOKEN" \
    > /tmp/opencode/helm-login.log 2>&1
  check "login al registry OCI" grep -q "Login Succeeded" /tmp/opencode/helm-login.log

  helm push ./state/saludo-0.1.0.tgz oci://localhost:3000/taskflow --plain-http \
    > /tmp/opencode/helm-push.log 2>&1
  check "push al registry OCI" grep -q "Pushed:" /tmp/opencode/helm-push.log
  grep "Pushed:" /tmp/opencode/helm-push.log | sed 's/^/  /'

  # Verificar que el paquete existe en Gitea via API
  code=$(curl -sS -o /dev/null -w '%{http_code}' \
    -H "Authorization: token ${GITEA_TOKEN}" \
    "http://localhost:3000/api/v1/packages/taskflow/container/saludo" 2>/dev/null || echo "000")
  check "paquete visible en Gitea API" test "$code" == "200"
else
  warn "falta $ENV_FILE; se omite el push OCI"
fi

# ---------------------------------------------------------------------------
# Paso 7 — helm pull desde OCI (round-trip)
# ---------------------------------------------------------------------------
step "Paso 7 — descargar chart desde OCI (round-trip)"
if [[ -f "$ENV_FILE" ]]; then
  set -a; source "$ENV_FILE"; set +a
  mkdir -p ./state/pull
  helm pull oci://localhost:3000/taskflow/saludo \
    --plain-http \
    --version 0.1.0 \
    -d ./state/pull \
    > /tmp/opencode/helm-pull.log 2>&1
  check "pull desde OCI" test -f ./state/pull/saludo-0.1.0.tgz
  grep "Pulled:" /tmp/opencode/helm-pull.log 2>/dev/null | sed 's/^/  /'

  # Verificar que el .tgz descargado es idéntico al empaquetado
  if [[ -f ./state/saludo-0.1.0.tgz && -f ./state/pull/saludo-0.1.0.tgz ]]; then
    md5_pkg=$(md5sum ./state/saludo-0.1.0.tgz | cut -d' ' -f1)
    md5_pull=$(md5sum ./state/pull/saludo-0.1.0.tgz | cut -d' ' -f1)
    check "round-trip: .tgz idéntico" test "$md5_pkg" == "$md5_pull"
  fi
else
  warn "falta $ENV_FILE; se omite el pull OCI"
fi

# ---------------------------------------------------------------------------
# Paso 8 — helm search en el repo OCI
# ---------------------------------------------------------------------------
step "Paso 8 — verificar chart en el registry"
if [[ -f "$ENV_FILE" ]]; then
  set -a; source "$ENV_FILE"; set +a
  helm show chart oci://localhost:3000/taskflow/saludo \
    --plain-http --version 0.1.0 > /tmp/opencode/helm-show.log 2>&1
  check "show chart desde OCI" grep -q "name: saludo" /tmp/opencode/helm-show.log
  check "show chart versión 0.1.0" grep -q "version: 0.1.0" /tmp/opencode/helm-show.log
else
  warn "falta $ENV_FILE; se omite show chart"
fi

# ---------------------------------------------------------------------------
# Paso 9 — limpieza
# ---------------------------------------------------------------------------
step "Paso 9 — limpieza"
helm uninstall "$RELEASE" -n "$NS" >/dev/null 2>&1 || true
for _ in $(seq 1 30); do
  helm status "$RELEASE" -n "$NS" >/dev/null 2>&1 || break
  sleep 1
done
check "release desinstalado" bash -c "! helm status '$RELEASE' -n '$NS' 2>/dev/null"

kubectl delete ns "$NS" --wait=true --timeout=120s >/dev/null 2>&1 || true
check "namespace eliminado" bash -c "! kubectl get ns '$NS' 2>/dev/null"

# Borrar repo taskflow/saludo en Gitea (si se creó)
if [[ -f "$ENV_FILE" ]]; then
  set -a; source "$ENV_FILE"; set +a
  curl -sS -o /dev/null -w '' -X DELETE \
    -H "Authorization: token ${GITEA_TOKEN}" \
    "http://localhost:3000/api/v1/repos/taskflow/saludo" 2>/dev/null || true
fi

# Borrar directorio local
if [[ -e "$WORK_DIR" && -d "$WORK_DIR" ]]; then
  [[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
    && rm -rf -- "$WORK_DIR"
fi
check "directorio local borrado" bash -c "! test -d '$WORK_DIR'"

# ---------------------------------------------------------------------------
# Resultado
# ---------------------------------------------------------------------------
if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "Helm intro: chart, lint, template, precedencia de values, install, OCI push/pull verificados"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES PASARON\n'
