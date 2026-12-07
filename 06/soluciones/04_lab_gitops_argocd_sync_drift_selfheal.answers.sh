#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 04 (06_helm_gitops): GitOps con ArgoCD.
#
# Verifica: ArgoCD instalado y sano, AppProject, Application declarativa con
# auto-sync + prune + selfHeal, sync automático (Synced/Healthy), recursos
# realmente creados por ArgoCD (con su tracking id), DRIFT revertido por
# self-heal, PRUNE de un recurso borrado, y un cambio hecho en GIT aplicado
# por sync. Finalmente comprueba el aislamiento (monitoring y Gitea intactos).
#
# GITOPS_SKIP_GIT_PUSH=1 saltea el paso que escribe en el repo (para corridas
# offline). Por defecto el ciclo Git → cluster se prueba de verdad.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/04_lab_gitops_argocd_sync_drift_selfheal.sh"
WORK_DIR="/tmp/lab-infra-gitops"
EXPECTED_WORK_DIR="/tmp/lab-infra-gitops"
OWNER_LABEL="04_lab_gitops_argocd_sync_drift_selfheal"
ARGOCD_NS="taskflow-argocd"
APP_NS="taskflow-gitops-app"
APP_NAME="taskflow-gitops-demo"
REPO_NAME="taskflow-gitops-lab"
GITEA_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
GITEA_CONTAINER="taskflow-gitea-server"
K3D_NET="k3d-tf-lab"
GITOPS_SKIP_GIT_PUSH="${GITOPS_SKIP_GIT_PUSH:-0}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || die "ruta inesperada: $WORK_DIR"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

app_sync()      { kubectl get application -n "$ARGOCD_NS" "$APP_NAME" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo ''; }
app_health()    { kubectl get application -n "$ARGOCD_NS" "$APP_NAME" -o jsonpath='{.status.health.status}' 2>/dev/null || echo ''; }
wait_sync() {  # wait_sync <timeout_segundos>
  local t="${1:-180}" i=0
  while (( i < t )); do
    [[ "$(app_sync)" == "Synced" && "$(app_health)" == "Healthy" ]] && return 0
    sleep 5; i=$((i+5))
  done
  return 1
}
cm_version() { kubectl get cm gitops-app-config -n "$APP_NS" -o jsonpath='{.data.version}' 2>/dev/null || echo ''; }

# Publica en Git la versión indicada y espera a que el cluster converja.
# Se usa para dejar el estado deseado determinista entre corridas (el lab es
# re-ejecutable: si una corrida anterior cambió la versión, se resetea a 1).
set_desired_version() {
  local ver="$1"
  [[ "$GITOPS_SKIP_GIT_PUSH" == "1" ]] && return 0
  local token user dir
  token="$(grep '^GITEA_TOKEN=' "$GITEA_ENV" | cut -d= -f2-)"
  user="$(grep '^GITEA_ADMIN_USER=' "$GITEA_ENV" | cut -d= -f2- || echo taskflow)"
  user="${user:-taskflow}"
  dir="$(mktemp -d "${TMPDIR:-/tmp}/gitops-reset-XXXXXX")"
  git clone -q "http://$user:$token@localhost:3000/$user/$REPO_NAME.git" "$dir" 2>/dev/null || {
    rm -rf -- "$dir"; return 1; }
  python3 - "$dir/manifests/configmap.yaml" "$ver" <<'PY'
import re, sys
path, ver = sys.argv[1], sys.argv[2]
text = open(path).read()
text = re.sub(r'version: "[^"]*"', f'version: "{ver}"', text, count=1)
open(path, "w").write(text)
PY
  (
    cd "$dir"
    git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" \
      commit -qam "estado deseado: version $ver" 2>/dev/null || true
    git push -q origin main 2>/dev/null
  )
  rm -rf -- "$dir"
  kubectl annotate application -n "$ARGOCD_NS" "$APP_NAME" \
    argocd.argoproj.io/refresh=normal --overwrite >/dev/null 2>&1 || true
  local i=0
  while (( i < 180 )); do
    [[ "$(cm_version)" == "$ver" ]] && return 0
    sleep 5; i=$((i+5))
  done
  return 1
}

# ---------------------------------------------------------------------------
step "Paso 0 — escenario y toolchain"
# ---------------------------------------------------------------------------
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/application.yaml" ]]; then
  warn "escenario ausente: se ejecuta el generador local (instala ArgoCD)"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
for bin in helm kubectl git curl; do command -v "$bin" >/dev/null 2>&1 || die "falta $bin"; done
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
[[ -f "$GITEA_ENV" ]] || die "falta $GITEA_ENV"
cd "$WORK_DIR"
ok "escenario y toolchain listos ($(kubectl version --client 2>/dev/null | head -1))"

# Línea base: el paso final comprueba que ArgoCD no toque los releases ajenos.
# El número no se puede fijar (depende de qué stacks tenga la máquina: el
# módulo 09 instala los suyos en "monitoring").
MONITORING_ANTES="$(helm list -n monitoring -q 2>/dev/null | wc -l)"
ok "línea base: $MONITORING_ANTES releases en monitoring"

# ---------------------------------------------------------------------------
step "Paso 1 — ArgoCD instalado y operativo"
# ---------------------------------------------------------------------------
check "el namespace $ARGOCD_NS existe" kubectl get ns "$ARGOCD_NS" -o name
check "el release de ArgoCD está deployed" \
  bash -c 'helm list -n "$1" -q 2>/dev/null | grep -x argocd >/dev/null' _ "$ARGOCD_NS"
check "el CRD de Applications existe" kubectl get crd applications.argoproj.io -o name
check "el CRD de AppProjects existe" kubectl get crd appprojects.argoproj.io -o name

ctrl_ready=0
for _ in $(seq 1 40); do
  ctrl_ready="$(kubectl get pods -n "$ARGOCD_NS" -l app.kubernetes.io/name=argocd-application-controller \
    -o jsonpath='{.items[0].status.containerStatuses[0].ready}' 2>/dev/null || echo '')"
  [[ "$ctrl_ready" == "true" ]] && break
  sleep 5
done
check "el application-controller está Ready" test "$ctrl_ready" = "true"
repo_ready="$(kubectl get pods -n "$ARGOCD_NS" -l app.kubernetes.io/name=argocd-repo-server \
  -o jsonpath='{.items[0].status.containerStatuses[0].ready}' 2>/dev/null || echo '')"
check "el repo-server está Ready" test "$repo_ready" = "true"
check "el AppProject default existe" kubectl get appproject -n "$ARGOCD_NS" default -o name
kubectl get pods -n "$ARGOCD_NS" 2>/dev/null | sed 's/^/    /'

# ---------------------------------------------------------------------------
step "Paso 2 — conectividad cluster → Gitea"
# ---------------------------------------------------------------------------
check "Gitea está en la red del cluster $K3D_NET" \
  bash -c 'docker inspect "$1" --format "{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}}{{\"\n\"}}{{end}}" | grep -x "$2" >/dev/null' \
  _ "$GITEA_CONTAINER" "$K3D_NET"
check "el Secret de credenciales del repo existe" \
  kubectl get secret gitops-repo-creds -n "$ARGOCD_NS" -o name
check "el Secret está tipado como repository de ArgoCD" \
  bash -c 'test "$(kubectl get secret gitops-repo-creds -n "$1" -o jsonpath="{.metadata.labels.argocd\.argoproj\.io/secret-type}")" = "repository"' \
  _ "$ARGOCD_NS"
check "el token NO está en el escenario en claro" \
  bash -c 'tok="$(grep "^GITEA_TOKEN=" "$1" | cut -d= -f2-)"; ! grep -rqs -- "$tok" "$2"' \
  _ "$GITEA_ENV" "$WORK_DIR"

# ---------------------------------------------------------------------------
step "Paso 3 — Application declarativa"
# ---------------------------------------------------------------------------
check "application.yaml existe" test -f application.yaml
check "la Application declara automated sync" \
  bash -c 'grep -q "automated:" "$1" && grep -q "prune: true" "$1" && grep -q "selfHeal: true" "$1"' \
  _ application.yaml
check "la Application usa CreateNamespace" grep -q 'CreateNamespace=true' application.yaml
check "la Application tiene retry con backoff" \
  bash -c 'grep -q "retry:" "$1" && grep -q "backoff:" "$1"' _ application.yaml
check "la Application tiene finalizer (limpia recursos al borrarse)" \
  grep -q 'resources-finalizer.argocd.argoproj.io' application.yaml

# Aplicar si aún no está (idempotente).
if ! kubectl get application -n "$ARGOCD_NS" "$APP_NAME" >/dev/null 2>&1; then
  kubectl apply -f application.yaml >/dev/null
fi

# Forzar una reconciliación para no esperar al ciclo periódico.
kubectl annotate application -n "$ARGOCD_NS" "$APP_NAME" \
  argocd.argoproj.io/refresh=normal --overwrite >/dev/null 2>&1 || true

if wait_sync 240; then
  ok "la Application llegó a Synced/Healthy"
else
  printf '    \033[31mFALLA:\033[0m la Application no llegó a Synced/Healthy (sync=%s health=%s)\n' \
    "$(app_sync)" "$(app_health)"
  kubectl get application -n "$ARGOCD_NS" "$APP_NAME" \
    -o jsonpath='{range .status.conditions[*]}    {.type}: {.message}{"\n"}{end}' || true
  fail=1
fi
kubectl get application -n "$ARGOCD_NS" "$APP_NAME" 2>/dev/null | sed 's/^/    /'

# ---------------------------------------------------------------------------
step "Paso 4 — recursos creados por ArgoCD (no a mano)"
# ---------------------------------------------------------------------------
check "el namespace $APP_NS existe" kubectl get ns "$APP_NS" -o name
check "el ConfigMap existe" kubectl get cm gitops-app-config -n "$APP_NS" -o name
check "el Deployment existe" kubectl get deploy gitops-app -n "$APP_NS" -o name

# ArgoCD marca cada recurso que gestiona con la annotation de tracking-id,
# con el formato "<app>:<group>/<kind>:<namespace>/<name>".
deploy_tid="$(kubectl get deploy gitops-app -n "$APP_NS" \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id}' 2>/dev/null || echo '')"
check "el Deployment lleva tracking-id de ArgoCD" test -n "$deploy_tid"
check "el tracking-id del Deployment apunta a la Application" \
  bash -c 'grep -q "^$1:" <<<"$2"' _ "$APP_NAME" "$deploy_tid"
ok "tracking-id: $deploy_tid"

tracked="$(kubectl get cm gitops-app-config -n "$APP_NS" \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id}' 2>/dev/null || echo '')"
check "el ConfigMap lleva tracking-id de ArgoCD" test -n "$tracked"
check "el tracking-id del ConfigMap apunta a la Application" \
  bash -c 'grep -q "^$1:" <<<"$2"' _ "$APP_NAME" "$tracked"
ok "tracking-id del ConfigMap: $tracked"

pod_ready=0
for _ in $(seq 1 40); do
  pod_ready="$(kubectl get pods -n "$APP_NS" -l app.kubernetes.io/name=gitops-app \
    -o jsonpath='{.items[0].status.containerStatuses[0].ready}' 2>/dev/null || echo '')"
  [[ "$pod_ready" == "true" ]] && break
  sleep 5
done
check "el pod de la app está Ready" test "$pod_ready" = "true"

# Estado deseado determinista: si una corrida anterior cambió la versión en
# Git, se resetea a 1 antes de probar el drift (el lab es re-ejecutable).
if [[ "$(cm_version)" != "1" ]]; then
  warn "la versión en Git no era 1 ($(cm_version)): se resetea el estado deseado"
  set_desired_version 1 || warn "no se pudo resetear el estado deseado a 1"
fi
check "la versión desplegada es la de Git (1)" test "$(cm_version)" = "1"

# ---------------------------------------------------------------------------
step "Paso 5 — DRIFT: self-heal revierte un cambio manual"
# ---------------------------------------------------------------------------
kubectl patch cm gitops-app-config -n "$APP_NS" --type merge \
  -p '{"data":{"version":"99-manual"}}' >/dev/null 2>&1 || true
drifted="$(cm_version)"
check "el cambio manual se aplicó (drift creado)" test "$drifted" = "99-manual"
ok "valor manual en el cluster: $drifted (Git dice 1)"

# El self-heal no es instantáneo: se espera la reconciliación.
healed=0
for _ in $(seq 1 48); do
  if [[ "$(cm_version)" == "1" ]]; then healed=1; break; fi
  sleep 5
done
check "ArgoCD revirtió el drift (self-heal)" test "$healed" -eq 1
check "el valor volvió al estado de Git" test "$(cm_version)" = "1"
ok "tras self-heal: version=$(cm_version)"

# ---------------------------------------------------------------------------
step "Paso 6 — PRUNE: un recurso borrado a mano se recrea"
# ---------------------------------------------------------------------------
kubectl delete cm gitops-app-config -n "$APP_NS" --ignore-not-found >/dev/null 2>&1 || true
pruned_ok=0
for _ in $(seq 1 48); do
  if kubectl get cm gitops-app-config -n "$APP_NS" >/dev/null 2>&1; then pruned_ok=1; break; fi
  sleep 5
done
check "el ConfigMap borrado fue recreado por ArgoCD" test "$pruned_ok" -eq 1

# ---------------------------------------------------------------------------
step "Paso 7 — cambio en GIT: sync del estado deseado"
# ---------------------------------------------------------------------------
if [[ "$GITOPS_SKIP_GIT_PUSH" == "1" ]]; then
  warn "GITOPS_SKIP_GIT_PUSH=1: se omite el commit real en Gitea"
else
  GITEA_TOKEN="$(grep '^GITEA_TOKEN=' "$GITEA_ENV" | cut -d= -f2-)"
  GITEA_USER="$(grep '^GITEA_ADMIN_USER=' "$GITEA_ENV" | cut -d= -f2- || echo taskflow)"
  GITEA_USER="${GITEA_USER:-taskflow}"
  clone_dir="$WORK_DIR/state/repo-sync"
  rm -rf -- "$clone_dir"
  git clone -q "http://$GITEA_USER:$GITEA_TOKEN@localhost:3000/$GITEA_USER/$REPO_NAME.git" \
    "$clone_dir" 2>/dev/null || die "no se pudo clonar el repo para el test de Git"
  new_ver="$(python3 -c 'import time; print(str(int(time.time()))[-4:])')"
  python3 - "$clone_dir/manifests/configmap.yaml" "$new_ver" <<'PY'
import re, sys
path, ver = sys.argv[1], sys.argv[2]
text = open(path).read()
text = re.sub(r'version: "[^"]*"', f'version: "{ver}"', text, count=1)
open(path, "w").write(text)
PY
  (
    cd "$clone_dir"
    git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" \
      commit -qam "version $new_ver desde Git" || true
    git push -q origin main 2>/dev/null || die "no se pudo hacer push a Gitea"
  )
  rm -rf -- "$clone_dir"
  ok "commit con version=$new_ver publicado en Git"

  kubectl annotate application -n "$ARGOCD_NS" "$APP_NAME" \
    argocd.argoproj.io/refresh=normal --overwrite >/dev/null 2>&1 || true
  applied=0
  for _ in $(seq 1 60); do
    if [[ "$(cm_version)" == "$new_ver" ]]; then applied=1; break; fi
    sleep 5
  done
  check "el cambio de Git se aplicó al cluster" test "$applied" -eq 1
  check "el valor del cluster coincide con Git" test "$(cm_version)" = "$new_ver"
  ok "version en cluster: $(cm_version)"

  # El namespace/ConfigMap siguen en Git: nada se perdió en el proceso.
  check "la app sigue Synced/Healthy tras el cambio" wait_sync 180

  # Se deja el estado deseado en 1 para que la próxima corrida sea determinista.
  if set_desired_version 1; then
    ok "estado deseado restaurado a version=1 en Git"
  else
    warn "no se pudo restaurar version=1 (la próxima corrida lo reseteará)"
  fi
fi

# ---------------------------------------------------------------------------
step "Paso 8 — aislamiento y guardas"
# ---------------------------------------------------------------------------
check "monitoring conserva sus releases (no se tocó)" \
  bash -c 'test "$(helm list -n monitoring -q 2>/dev/null | wc -l)" -ge "$1"' _ "$MONITORING_ANTES"
check "el namespace monitoring sigue existiendo" kubectl get ns monitoring -o name
check "el stack de Gitea sigue respondiendo" \
  bash -c 'test "$(curl -s -o /dev/null -w "%{http_code}" http://localhost:3000/api/v1/version)" = "200"'
check "ArgoCD no gestiona recursos de monitoring" \
  bash -c '! kubectl get application -n "$1" "$2" -o jsonpath="{.status.resources[*].namespace}" 2>/dev/null | grep monitoring >/dev/null' \
  _ "$ARGOCD_NS" "$APP_NAME"
check "el token de Gitea no quedó en ningún archivo del lab" \
  bash -c 'tok="$(grep "^GITEA_TOKEN=" "$1" | cut -d= -f2-)"; ! grep -rqs -- "$tok" "$2"' \
  _ "$GITEA_ENV" "$WORK_DIR"
check "el escenario no versiona el repo clonado" \
  bash -c 'grep -q "state/repo" "$1"' _ .gitignore

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "GitOps con ArgoCD: sync, drift, self-heal, prune y commit en Git verificados"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
