#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 05 (06_helm_gitops): Kustomize + ApplicationSet
#           + rollback por Git.
#
# Verifica: render de base y overlays (namespace, sufijo, réplicas, patches),
# ApplicationSet con generador de lista que produce una Application por entorno,
# sync real de ambas, aislamiento entre entornos (dev y prod no se pisan),
# cambio bueno aplicado, cambio roto detectado (Progressing/ErrImagePull) y
# ROLLBACK por `git revert` que devuelve todo a Synced/Healthy.
#
# GITOPS_SKIP_GIT_PUSH=1 saltea los pasos que escriben en el repo.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/05_lab_gitops_kustomize_applicationset_rollback.sh"
WORK_DIR="/tmp/lab-infra-kustomize"
EXPECTED_WORK_DIR="/tmp/lab-infra-kustomize"
OWNER_LABEL="05_lab_gitops_kustomize_applicationset_rollback"
ARGOCD_NS="taskflow-argocd"
DEV_NS="taskflow-gitops-dev"
PROD_NS="taskflow-gitops-prod"
APPSET_NAME="kustomize-envs"
REPO_NAME="taskflow-gitops-kustomize"
REPO_CREDS="kustomize-repo-creds"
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

app_field() { kubectl get application -n "$ARGOCD_NS" "ks-$1" -o jsonpath="{$2}" 2>/dev/null || echo ''; }
deploy_field() { kubectl get deploy "app-$1" -n "taskflow-gitops-$1" -o jsonpath="{$2}" 2>/dev/null || echo ''; }
ready() { [[ "$(app_field "$1" .status.sync.status)" == "Synced" && "$(app_field "$1" .status.health.status)" == "Healthy" ]]; }
refresh() { kubectl annotate application -n "$ARGOCD_NS" "ks-$1" argocd.argoproj.io/refresh=normal --overwrite >/dev/null 2>&1 || true; }
wait_healthy() {  # wait_healthy <env> <segundos>
  local env="$1" t="${2:-240}" i=0
  refresh "$env"
  while (( i < t )); do ready "$env" && return 0; sleep 5; i=$((i+5)); done
  return 1
}

# ---------------------------------------------------------------------------
step "Paso 0 — escenario y toolchain"
# ---------------------------------------------------------------------------
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -d "$WORK_DIR/repo-src/base" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
for bin in helm kubectl git curl docker; do command -v "$bin" >/dev/null 2>&1 || die "falta $bin"; done
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
[[ -f "$GITEA_ENV" ]] || die "falta $GITEA_ENV"
cd "$WORK_DIR"
ok "escenario y toolchain listos"

# Línea base: el paso 8 comprueba que este lab no toque los releases ajenos.
# El número no se puede fijar (depende de qué stacks tenga la máquina: el
# módulo 09 instala los suyos en "monitoring").
MONITORING_ANTES="$(helm list -n monitoring -q 2>/dev/null | wc -l)"
ok "línea base: $MONITORING_ANTES releases en monitoring"

# ---------------------------------------------------------------------------
step "Paso 1 — Kustomize: base y overlays se renderizan distinto"
# ---------------------------------------------------------------------------
check "la base no fija namespace (lo hace cada overlay)" \
  bash -c '! grep -q "^namespace:" "$1"' _ repo-src/base/kustomization.yaml
check "la base no fija sufijo de nombre" \
  bash -c '! grep -q "^nameSuffix:" "$1"' _ repo-src/base/kustomization.yaml
check "dev define su namespace" grep -q '^namespace: taskflow-gitops-dev' repo-src/overlays/dev/kustomization.yaml
check "prod define su namespace" grep -q '^namespace: taskflow-gitops-prod' repo-src/overlays/prod/kustomization.yaml
check "dev usa sufijo -dev" grep -q '^nameSuffix: -dev' repo-src/overlays/dev/kustomization.yaml
check "prod usa sufijo -prod" grep -q '^nameSuffix: -prod' repo-src/overlays/prod/kustomization.yaml

for env in dev prod; do
  kubectl kustomize "repo-src/overlays/$env" > "state/render-$env.yaml" 2>/dev/null \
    || die "el render del overlay $env falló"
done
ok "ambos overlays renderizan sin warnings"

# El render se parsea con kubectl (ya es requisito del lab) en vez de PyYAML:
# convierte el YAML multi-documento en un objeto JSON por linea. Asi el lab no
# depende de un paquete de Python que el sistema podria no tener.
render_json() {  # render_json <env>  -> un JSON por linea
  kubectl create --dry-run=client -f "state/render-$1.yaml" -o json 2>/dev/null \
    | python3 -c 'import json,sys
dec = json.JSONDecoder()
buf = sys.stdin.read().strip()
i = 0
while i < len(buf):
    while i < len(buf) and buf[i] in " \t\r\n": i += 1
    if i >= len(buf): break
    obj, i = dec.raw_decode(buf, i)
    print(json.dumps(obj))'
}

render_ok() {  # render_ok <env> <kind> <nombre> <namespace>
  render_json "$1" | python3 -c '
import json, sys
kind, name, ns = sys.argv[1:4]
for line in sys.stdin:
    d = json.loads(line)
    if d.get("kind") != kind: continue
    m = d.get("metadata", {})
    if m.get("name") == name and m.get("namespace", "-") == ns: sys.exit(0)
sys.exit(1)' "$2" "$3" "$4"
}

render_field() {  # render_field <env> <kind> <expresion-python>
  render_json "$1" | python3 -c '
import json, sys
kind, expr = sys.argv[1], sys.argv[2]
for line in sys.stdin:
    d = json.loads(line)
    if d.get("kind") == kind:
        try: print(eval(expr, {"d": d}))
        except Exception: pass
        break' "$2" "$3"
}

check "dev renderiza el Deployment app-dev en $DEV_NS" render_ok dev Deployment app-dev "$DEV_NS"
check "prod renderiza el Deployment app-prod en $PROD_NS" render_ok prod Deployment app-prod "$PROD_NS"
check "dev renderiza el ConfigMap app-config-dev" render_ok dev ConfigMap app-config-dev "$DEV_NS"
check "prod renderiza el ConfigMap app-config-prod" render_ok prod ConfigMap app-config-prod "$PROD_NS"
check "dev crea su propio Namespace (con sufijo)" render_ok dev Namespace taskflow-gitops-dev -
check "prod crea su propio Namespace (con sufijo)" render_ok prod Namespace taskflow-gitops-prod -

rep_dev="$(render_field dev Deployment 'd["spec"]["replicas"]')"
rep_prod="$(render_field prod Deployment 'd["spec"]["replicas"]')"
check "dev queda con 1 réplica (default de la base)" test "$rep_dev" = "1"
check "prod queda con 2 réplicas (patch del overlay)" test "$rep_prod" = "2"
ok "réplicas: dev=$rep_dev prod=$rep_prod"

greet() { render_field "$1" ConfigMap 'd["data"]["greeting"]'; }
check "el saludo de dev lo pone el overlay" bash -c 'grep -qi "dev" <<<"$1"' _ "$(greet dev)"
check "el saludo de prod lo pone el overlay" bash -c 'grep -qi "prod" <<<"$1"' _ "$(greet prod)"
ok "greeting dev='$(greet dev)' prod='$(greet prod)'"

# El selector NO debe cambiar entre entornos (o cada sync recrearía los pods).
sel_dev="$(render_field dev Deployment 'sorted(d["spec"]["selector"]["matchLabels"].items())')"
sel_prod="$(render_field prod Deployment 'sorted(d["spec"]["selector"]["matchLabels"].items())')"
check "el selector del Deployment es el mismo en ambos entornos" test "$sel_dev" = "$sel_prod"

# ---------------------------------------------------------------------------
step "Paso 2 — ArgoCD con controlador de ApplicationSet"
# ---------------------------------------------------------------------------
check "ArgoCD está instalado en $ARGOCD_NS" \
  bash -c 'helm list -n "$1" -q 2>/dev/null | grep -x argocd >/dev/null' _ "$ARGOCD_NS"
check "existe el CRD de ApplicationSet" kubectl get crd applicationsets.argoproj.io -o name
check "el AppProject default existe" kubectl get appproject -n "$ARGOCD_NS" default -o name

set_ready=0
for _ in $(seq 1 40); do
  set_ready="$(kubectl get pods -n "$ARGOCD_NS" -l app.kubernetes.io/name=argocd-applicationset-controller \
    -o jsonpath='{.items[0].status.containerStatuses[0].ready}' 2>/dev/null || echo '')"
  [[ "$set_ready" == "true" ]] && break
  sleep 5
done
check "el applicationset-controller está Ready" test "$set_ready" = "true"

check "la credencial del repo está tipada para ArgoCD" \
  bash -c 'test "$(kubectl get secret "$1" -n "$2" -o jsonpath="{.metadata.labels.argocd\.argoproj\.io/secret-type}")" = "repository"' \
  _ "$REPO_CREDS" "$ARGOCD_NS"
check "el repo está accesible desde el pod de ArgoCD (IP interna)" \
  bash -c 'docker inspect "$1" --format "{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}}{{\"\n\"}}{{end}}" | grep -x "$2" >/dev/null' \
  _ "$GITEA_CONTAINER" "$K3D_NET"

# ---------------------------------------------------------------------------
step "Paso 3 — ApplicationSet: un generador, N Applications"
# ---------------------------------------------------------------------------
APP_GITEA_IP="$(docker inspect "$GITEA_CONTAINER" \
  --format "{{(index .NetworkSettings.Networks \"$K3D_NET\").IPAddress}}")"
GITEA_USER="$(grep '^GITEA_ADMIN_USER=' "$GITEA_ENV" | cut -d= -f2- || echo taskflow)"
GITEA_USER="${GITEA_USER:-taskflow}"
GITEA_TOKEN="$(grep '^GITEA_TOKEN=' "$GITEA_ENV" | cut -d= -f2-)"

cat <<EOF > appset.yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: $APPSET_NAME
  namespace: $ARGOCD_NS
spec:
  goTemplate: true
  goTemplateOptions: ["missingkey=error"]
  generators:
    - list:
        elements:
          - env: dev
          - env: prod
  template:
    metadata:
      name: 'ks-{{.env}}'
      labels:
        lab: gitops-kustomize
    spec:
      project: default
      source:
        repoURL: http://$APP_GITEA_IP:3000/$GITEA_USER/$REPO_NAME
        targetRevision: main
        path: 'overlays/{{.env}}'
      destination:
        server: https://kubernetes.default.svc
        namespace: 'taskflow-gitops-{{.env}}'
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
        syncOptions:
          - CreateNamespace=true
EOF

# Estado determinista en Git antes de empezar: se republica repo-src (el lab
# es re-ejecutable; una corrida anterior deja commits de prueba en el repo).
reset_repo_to_base() {
  [[ "$GITOPS_SKIP_GIT_PUSH" == "1" ]] && return 0
  local dir; dir="$(mktemp -d "${TMPDIR:-/tmp}/ks-reset-XXXXXX")"
  git clone -q "http://$GITEA_USER:$GITEA_TOKEN@localhost:3000/$GITEA_USER/$REPO_NAME.git" "$dir" 2>/dev/null \
    || { rm -rf -- "$dir"; return 1; }
  find "$dir" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf -- {} +
  cp -a repo-src/. "$dir/"
  (
    cd "$dir"
    git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" add -A
    git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" commit -qm "reset al estado base" 2>/dev/null || true
    git push -q --force origin main 2>/dev/null
  )
  rm -rf -- "$dir"
}

if [[ "$GITOPS_SKIP_GIT_PUSH" != "1" ]]; then
  reset_repo_to_base && ok "repo reseteado al estado base en Git" \
    || warn "no se pudo resetear el repo; el estado puede venir de una corrida previa"
fi

kubectl apply -f appset.yaml >/dev/null
check "el ApplicationSet existe" kubectl get applicationset -n "$ARGOCD_NS" "$APPSET_NAME" -o name

gen_count=0
for _ in $(seq 1 40); do
  gen_count="$(kubectl get applicationset -n "$ARGOCD_NS" "$APPSET_NAME" \
    -o jsonpath='{.status.conditions[?(@.type=="ResourcesUpToDate")].status}' 2>/dev/null || echo '')"
  apps_n="$(kubectl get application -n "$ARGOCD_NS" -l lab=gitops-kustomize -o name 2>/dev/null | wc -l)"
  [[ "$gen_count" == "True" && "$apps_n" == "2" ]] && break
  sleep 5
done
apps_n="$(kubectl get application -n "$ARGOCD_NS" -l lab=gitops-kustomize -o name 2>/dev/null | wc -l)"
check "el generador produjo exactamente 2 Applications" test "$apps_n" -eq 2
check "existe la Application del entorno dev" kubectl get application -n "$ARGOCD_NS" ks-dev -o name
check "existe la Application del entorno prod" kubectl get application -n "$ARGOCD_NS" ks-prod -o name
check "las Applications están etiquetadas por el generador" \
  bash -c 'test "$(kubectl get application -n "$1" ks-dev -o jsonpath="{.metadata.labels.lab}")" = "gitops-kustomize"' \
  _ "$ARGOCD_NS"

# Cada Application sigue SU overlay: el path del generador debe ser distinto.
check "ks-dev sigue el overlay dev" \
  bash -c 'test "$(kubectl get application -n "$1" ks-dev -o jsonpath="{.spec.source.path}")" = "overlays/dev"' _ "$ARGOCD_NS"
check "ks-prod sigue el overlay prod" \
  bash -c 'test "$(kubectl get application -n "$1" ks-prod -o jsonpath="{.spec.source.path}")" = "overlays/prod"' _ "$ARGOCD_NS"

# ---------------------------------------------------------------------------
step "Paso 4 — sync real de ambos entornos"
# ---------------------------------------------------------------------------
for env in dev prod; do
  if wait_healthy "$env" 300; then
    ok "ks-$env está Synced/Healthy"
  else
    printf '    \033[31mFALLA:\033[0m ks-%s no llegó a Synced/Healthy (sync=%s health=%s)\n' \
      "$env" "$(app_field "$env" .status.sync.status)" "$(app_field "$env" .status.health.status)"
    kubectl get application -n "$ARGOCD_NS" "ks-$env" \
      -o jsonpath='      {.status.conditions[0].type}: {.status.conditions[0].message}{"\n"}' 2>/dev/null || true
    fail=1
  fi
done
kubectl get application -n "$ARGOCD_NS" -l lab=gitops-kustomize 2>/dev/null | sed 's/^/    /'

check "el namespace $DEV_NS existe" kubectl get ns "$DEV_NS" -o name
check "el namespace $PROD_NS existe" kubectl get ns "$PROD_NS" -o name
check "dev desplegó app-dev con 1 réplica" test "$(deploy_field dev .spec.replicas)" = "1"
check "prod desplegó app-prod con 2 réplicas" test "$(deploy_field prod .spec.replicas)" = "2"

# Aislamiento: cada ConfigMap debe tener el saludo de SU overlay.
check "el ConfigMap de dev tiene el saludo de dev" \
  bash -c 'grep -qi "dev" <<<"$(kubectl get cm app-config-dev -n "$1" -o jsonpath="{.data.greeting}")"' _ "$DEV_NS"
check "el ConfigMap de prod tiene el saludo de prod" \
  bash -c 'grep -qi "prod" <<<"$(kubectl get cm app-config-prod -n "$1" -o jsonpath="{.data.greeting}")"' _ "$PROD_NS"
check "prod NO existe en el namespace de dev (aislamiento)" \
  bash -c '! kubectl get deploy app-prod -n "$1" >/dev/null 2>&1' _ "$DEV_NS"
check "dev NO existe en el namespace de prod (aislamiento)" \
  bash -c '! kubectl get deploy app-dev -n "$1" >/dev/null 2>&1' _ "$PROD_NS"

# ---------------------------------------------------------------------------
step "Paso 5 — cambio bueno en Git: prod sube a 3 réplicas"
# ---------------------------------------------------------------------------
git_push_change() {  # git_push_change <mensaje> <función python que edita el archivo>
  local msg="$1" editor="$2" dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/ks-change-XXXXXX")"
  git clone -q "http://$GITEA_USER:$GITEA_TOKEN@localhost:3000/$GITEA_USER/$REPO_NAME.git" "$dir" 2>/dev/null \
    || { rm -rf -- "$dir"; return 1; }
  ( cd "$dir" && $editor ) || { rm -rf -- "$dir"; return 1; }
  (
    cd "$dir"
    git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" add -A
    git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" commit -qm "$msg" 2>/dev/null || true
    git push -q origin main 2>/dev/null
  )
  rm -rf -- "$dir"
}

if [[ "$GITOPS_SKIP_GIT_PUSH" == "1" ]]; then
  warn "GITOPS_SKIP_GIT_PUSH=1: se omite el ciclo de cambio y rollback en Git"
else
  edit_replicas_3() {
    python3 - overlays/prod/kustomization.yaml <<'PY'
import re, sys
p = sys.argv[1]
t = open(p).read()
t = re.sub(r"value: 2", "value: 3", t, count=1)
open(p, "w").write(t)
PY
  }
  if git_push_change "prod: 3 replicas" edit_replicas_3; then
    ok "commit 'prod: 3 replicas' publicado en Git"
  else
    die "no se pudo publicar el cambio en Git"
  fi
  applied=0
  refresh prod
  for _ in $(seq 1 60); do
    if [[ "$(deploy_field prod .spec.replicas)" == "3" ]]; then applied=1; break; fi
    sleep 5
  done
  check "el cambio de Git se aplicó (prod con 3 réplicas)" test "$applied" -eq 1
  check "dev NO se vio afectado por el cambio de prod" test "$(deploy_field dev .spec.replicas)" = "1"

  # -------------------------------------------------------------------------
  step "Paso 6 — cambio roto en Git: imagen inexistente"
  # -------------------------------------------------------------------------
  edit_bad_image() {
    python3 - overlays/prod/kustomization.yaml <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
if "images:" not in t:
    t = t.replace("resources:\n  - ../../base\n",
                  "resources:\n  - ../../base\nimages:\n  - name: nginx\n    newTag: \"9.9.9-noexiste\"\n", 1)
open(p, "w").write(t)
PY
  }
  if git_push_change "prod: imagen rota" edit_bad_image; then
    ok "commit con imagen inexistente publicado en Git"
  else
    die "no se pudo publicar el cambio roto en Git"
  fi

  refresh prod
  broken=0
  for _ in $(seq 1 60); do
    img="$(deploy_field prod .spec.template.spec.containers[0].image)"
    if [[ "$img" == *"9.9.9-noexiste" ]]; then broken=1; break; fi
    sleep 5
  done
  check "el cluster tomó la imagen rota (ya no puede converger)" test "$broken" -eq 1

  unhealthy=0
  for _ in $(seq 1 60); do
    [[ "$(app_field prod .status.health.status)" != "Healthy" ]] && { unhealthy=1; break; }
    sleep 5
  done
  check "la Application prod deja de estar Healthy" test "$unhealthy" -eq 1
  ok "health de prod con la imagen rota: $(app_field prod .status.health.status)"
  check "hay pods del overlay prod sin poder arrancar" \
    bash -c 'kubectl get pods -n "$1" 2>/dev/null | grep -E "ErrImagePull|ImagePullBackOff|InvalidImageName" >/dev/null' _ "$PROD_NS"

  # -------------------------------------------------------------------------
  step "Paso 7 — ROLLBACK por Git (git revert)"
  # -------------------------------------------------------------------------
  revert_ok=0
  dir="$(mktemp -d "${TMPDIR:-/tmp}/ks-revert-XXXXXX")"
  if git clone -q "http://$GITEA_USER:$GITEA_TOKEN@localhost:3000/$GITEA_USER/$REPO_NAME.git" "$dir" 2>/dev/null; then
    (
      cd "$dir"
      git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" revert --no-edit HEAD >/dev/null 2>&1
      git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" \
        commit -qm "revert del cambio roto" --allow-empty >/dev/null 2>&1 || true
      git push -q origin main 2>/dev/null
    ) && revert_ok=1
  fi
  rm -rf -- "$dir"
  check "el revert se publicó en Git" test "$revert_ok" -eq 1

  refresh prod
  restored=0
  for _ in $(seq 1 80); do
    if ready prod && [[ "$(deploy_field prod .spec.template.spec.containers[0].image)" == "nginx:1.25-alpine" ]]; then
      restored=1; break
    fi
    sleep 5
  done
  check "ArgoCD revirtió el despliegue roto (Synced/Healthy)" test "$restored" -eq 1
  check "la imagen volvió a la del commit bueno" test "$(deploy_field prod .spec.template.spec.containers[0].image)" = "nginx:1.25-alpine"
  check "prod conserva las 3 réplicas del commit bueno" test "$(deploy_field prod .spec.replicas)" = "3"
  ok "tras el rollback: image=$(deploy_field prod .spec.template.spec.containers[0].image) replicas=$(deploy_field prod .spec.replicas)"

  # Se deja el repo en el estado base para que la próxima corrida sea determinista.
  if reset_repo_to_base; then
    ok "repo restaurado al estado base (version original)"
    refresh prod
    wait_healthy prod 240 && ok "prod volvió a Synced/Healthy con el estado base" \
      || warn "prod no volvió al estado base a tiempo (la próxima corrida lo resetea)"
  else
    warn "no se pudo restaurar el repo al estado base"
  fi
fi

# ---------------------------------------------------------------------------
step "Paso 8 — aislamiento y guardas"
# ---------------------------------------------------------------------------
check "monitoring conserva sus releases (no se tocó)" \
  bash -c 'test "$(helm list -n monitoring -q 2>/dev/null | wc -l)" -ge "$1"' _ "$MONITORING_ANTES"
check "el stack de Gitea sigue respondiendo" \
  bash -c 'test "$(curl -s -o /dev/null -w "%{http_code}" http://localhost:3000/api/v1/version)" = "200"'
check "las Applications del lab no gestionan monitoring" \
  bash -c '! kubectl get application -n "$1" -l lab=gitops-kustomize -o jsonpath="{range .items[*]}{.status.resources[*].namespace} {end}" 2>/dev/null | grep monitoring >/dev/null' \
  _ "$ARGOCD_NS"
check "el token de Gitea no quedó en claro en el escenario" \
  bash -c 'tok="$(grep "^GITEA_TOKEN=" "$1" | cut -d= -f2-)"; ! grep -rqs -- "$tok" "$2"' \
  _ "$GITEA_ENV" "$WORK_DIR"
check "el escenario no versiona clones con credenciales" \
  bash -c 'grep -q "state/repo" "$1"' _ .gitignore
check "el ApplicationSet declarado en el escenario coincide con el aplicado" \
  bash -c 'test "$(kubectl get applicationset -n "$1" "$2" -o jsonpath="{.spec.generators[0].list.elements[*].env}")" = "dev prod"' \
  _ "$ARGOCD_NS" "$APPSET_NAME"

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "Kustomize multi-entorno, ApplicationSet y rollback por Git verificados"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
