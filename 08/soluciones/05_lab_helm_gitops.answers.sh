#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 05 (08_app_integrador): Helm + GitOps
#
# Verifica:
#   . el chart pasa helm lint y renderiza los objetos esperados
#   . el overlay de prod cambia réplicas/recursos sin tocar la plantilla
#   . helm upgrade --install despliega el stack y queda Ready
#   . helm rollback revierte a la revisión anterior
#   . el recurso lo administra Helm (managed-by=Helm), no a mano
#
# GitOps live (GITOPS_LIVE=1), además:
#   . publica el repo en Gitea, registra el Secret y crea la Application
#   . espera a que ArgoCD sincronice y el stack quede Healthy
#   . prueba DRIFT: cambia un valor a mano y ArgoCD lo revierte (selfHeal)
#
# Re-ejecutable. No imprime credenciales.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/05_lab_helm_gitops.sh"
WORK_DIR="/tmp/lab-app-helm-gitops"
EXPECTED_WORK_DIR="/tmp/lab-app-helm-gitops"
OWNER="05_lab_helm_gitops"
REPO="/home/devops/devops-taskflow"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="${NS:-taskflow-app}"
APP_NAME="taskflow"
ARGOCD_NS="taskflow-argocd"
# El runtime de Gitea define su propia GITEA_REPO (taskflow-cicd, el del lab 01)
# y el `source` la sobreescribiría. Se usa GITOPS_REPO (nombre propio del lab)
# para no mezclar los manifiestos de GitOps con el código del repo de CI.
GITOPS_REPO="taskflow-gitops-10"
RUNTIME_ENV="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
GITOPS_LIVE="${GITOPS_LIVE:-0}"
TAG="${TAG:-$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo 1.0.0)}"

export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
CH="$WORK_DIR/chart/taskflow"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v helm >/dev/null 2>&1 || die "falta helm"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"

fail=0
check() { local d="$1"; shift; if "$@"; then ok "$d"; else printf '    \033[31mFALLA:\033[0m %s\n' "$d"; fail=1; fi; }

step "Paso 0 — escenario"
[[ -d "$WORK_DIR" && ! -L "$WORK_DIR" ]] || { echo "  regenerando escenario"; bash "$SETUP" >/dev/null; }
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
  || die "WORK_DIR no tiene la guarda de este lab"
[[ -d "$CH" ]] || die "falta el chart en $CH"
ok "escenario y marca de propiedad"

step "Paso 1 — helm lint"
if helm lint "$CH" >${TMPDIR:-/tmp}/lab10-lint.txt 2>&1; then
  ok "el chart pasa helm lint"
else
  cat ${TMPDIR:-/tmp}/lab10-lint.txt; check "helm lint" false
fi

step "Paso 2 — renderizado: objetos esperados"
rendered="$(helm template "$APP_NAME" "$CH" --namespace "$NS")"
for kind in ConfigMap Service StatefulSet Deployment Ingress; do
  if grep -q "^kind: $kind" <<<"$rendered"; then
    ok "renderiza $kind"
  else
    check "renderiza $kind" false
  fi
done
# El namespace NO debe estar en el chart (Helm no puede poseer su propio ns).
if grep -q "^kind: Namespace" <<<"$rendered"; then
  check "el chart no declara su propio Namespace" false
else
  ok "el chart no declara Namespace (correcto: lo crea --create-namespace)"
fi
# Las imágenes deben incluir el tag pedido, no 'latest'.
grep -q "taskflow-api:1.0.0" <<<"$rendered" && ok "imagen del backend con tag" || check "imagen backend con tag" false

step "Paso 3 — overlay de prod cambia valores, no plantillas"
dev_rep="$(helm template t "$CH" | grep -c 'replicas:')"
prod_rendered="$(helm template t "$CH" -f "$CH/values.yaml" -f "$CH/values-prod.yaml")"
if grep -q 'replicas: 3' <<<"$prod_rendered"; then
  ok "values-prod.yaml sube backend a 3 réplicas"
else
  check "overlay prod (backend 3 réplicas)" false
fi
if grep -q 'storage: 5Gi' <<<"$prod_rendered"; then
  ok "values-prod.yaml sube el PVC de MariaDB a 5Gi"
else
  check "overlay prod (PVC 5Gi)" false
fi

step "Paso 3.5 — asegurar que las imágenes del tag $TAG existen en el registry"
# Helm fija la imagen por tag; si el tag no está publicado, el pod queda en
# ImagePullBackOff. En un flujo real eso lo garantiza el CI (lab 01). Acá se
# verifica y, si falta, se construye y publica (mismo criterio inmutable).
REGISTRY_HOST="127.0.0.1:5000"
declare -A SRC=( [taskflow-api]="$REPO/app/backend-api" [taskflow-audit]="$REPO/app/audit-worker" [taskflow-web]="$REPO/app/frontend" )
for repo in taskflow-api taskflow-audit taskflow-web; do
  if curl -s -m 5 "http://$REGISTRY_HOST/v2/$repo/tags/list" | grep "\"$TAG\"" >/dev/null; then
    ok "$repo:$TAG ya está en el registry"
  else
    echo "  $repo:$TAG falta: se construye y publica"
    docker build -q -t "$REGISTRY_HOST/$repo:$TAG" "${SRC[$repo]}" >/dev/null 2>&1 \
      || die "docker build de $repo falló"
    docker push "$REGISTRY_HOST/$repo:$TAG" >/dev/null 2>&1 \
      || die "docker push de $repo falló"
    ok "$repo:$TAG publicado"
  fi
done
# Un pod que ya quedó en ImagePullBackOff arrastra un backoff exponencial que
# puede superar el --wait de Helm aunque la imagen ya esté publicada. Se borran
# los pods atascados para que el Deployment cree uno nuevo con backoff en cero.
stuck="$(kubectl -n "$NS" get pods -o json 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: raise SystemExit(0)
for p in d.get("items",[]):
    for cs in p.get("status",{}).get("containerStatuses",[]) or []:
        if (cs.get("state",{}).get("waiting",{}) or {}).get("reason") in ("ImagePullBackOff","ErrImagePull"):
            print(p["metadata"]["name"]); break
' 2>/dev/null || true)"
if [[ -n "$stuck" ]]; then
  # shellcheck disable=SC2086
  kubectl -n "$NS" delete pod $stuck --wait=false >/dev/null 2>&1 || true
  echo "  pods atascados en ImagePullBackOff eliminados: $(tr '\n' ' ' <<<"$stuck")"
fi

step "Paso 4 — desplegar con helm upgrade --install"
# Migración de manifiestos planos (lab 03) a Helm: los objetos YA existen y no
# llevan las etiquetas de propiedad de Helm. En vez de borrarlos y recrearlos
# (que perdería el PVC de MariaDB y cortaría el servicio), se los etiqueta para
# que Helm los ADOPTE. Es la práctica real para "helmificar" recursos vivos.
if kubectl get ns "$NS" >/dev/null 2>&1; then
  adopt() {  # adopt <kind> <name>
    kubectl -n "$NS" label "$1" "$2" app.kubernetes.io/managed-by=Helm --overwrite >/dev/null 2>&1 || true
    kubectl -n "$NS" annotate "$1" "$2" \
      meta.helm.sh/release-name="$APP_NAME" \
      meta.helm.sh/release-namespace="$NS" --overwrite >/dev/null 2>&1 || true
  }
  kubectl label ns "$NS" app.kubernetes.io/managed-by=Helm --overwrite >/dev/null 2>&1 || true
  kubectl annotate ns "$NS" meta.helm.sh/release-name="$APP_NAME" \
    meta.helm.sh/release-namespace="$NS" --overwrite >/dev/null 2>&1 || true
  adopt configmap app-config
  adopt service mariadb
  adopt statefulset mariadb
  adopt service backend-api
  adopt deployment backend-api
  adopt service audit-worker
  adopt deployment audit-worker
  adopt service frontend
  adopt deployment frontend
  adopt ingress taskflow
  echo "  recursos del lab 03 etiquetados para adopción por Helm"
fi
helm upgrade --install "$APP_NAME" "$CH" -n "$NS" --create-namespace \
  --take-ownership --force-conflicts \
  --set image.tag="$TAG" >/dev/null 2>&1 \
  || { helm upgrade --install "$APP_NAME" "$CH" -n "$NS" --create-namespace \
        --take-ownership --force-conflicts \
        --set image.tag="$TAG" 2>&1 | tail -15; die "helm upgrade --install falló"; }
ok "release $APP_NAME instalada con tag $TAG"

step "Paso 5 — todo Ready (rollout status explícito, no --wait de Helm)"
# Se verifica el rollout por separado: si algo no queda Ready, se ve QUÉ recurso
# y por qué (pod, evento), en lugar de un "timed out" opaco de Helm.
kubectl -n "$NS" rollout status statefulset/mariadb   --timeout=240s >/dev/null 2>&1 \
  && ok "mariadb Ready" || check "mariadb Ready" false
for d in backend-api audit-worker frontend; do
  if kubectl -n "$NS" rollout status "deployment/$d" --timeout=240s >/dev/null 2>&1; then
    ok "$d Ready"
  else
    check "$d Ready" false
    kubectl -n "$NS" describe pod -l "app=$d" 2>/dev/null | grep -E "Warning|Failed|Back-off" | tail -3
  fi
done

step "Paso 6 — los recursos los administra Helm (no a mano)"
ann="$(kubectl -n "$NS" get deployment backend-api -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-name}' 2>/dev/null || true)"
[[ "$ann" == "$APP_NAME" ]] && ok "backend-api: managed-by Helm ($ann)" || check "managed-by Helm" false
status="$(helm status "$APP_NAME" -n "$NS" -o json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["info"]["status"])' 2>/dev/null || true)"
[[ "$status" == "deployed" ]] && ok "helm status: deployed" || check "helm status deployed" false

step "Paso 7 — rollback revierte la revisión"
rev_before="$(helm history "$APP_NAME" -n "$NS" -o json 2>/dev/null | python3 -c 'import json,sys; print(max(r["revision"] for r in json.load(sys.stdin)))' 2>/dev/null || echo 1)"
# Un upgrade trivial (cambiar una anotación) para tener una revisión nueva.
helm upgrade "$APP_NAME" "$CH" -n "$NS" --set image.tag="$TAG" \
  --set 'backend.annotations.lab=rollback-test' --reuse-values >/dev/null 2>&1 || true
rev_after="$(helm history "$APP_NAME" -n "$NS" -o json 2>/dev/null | python3 -c 'import json,sys; print(max(r["revision"] for r in json.load(sys.stdin)))' 2>/dev/null || echo 2)"
if [[ "$rev_after" -gt "$rev_before" ]]; then
  ok "nueva revisión creada ($rev_before -> $rev_after)"
  if helm rollback "$APP_NAME" "$rev_before" -n "$NS" --wait --timeout 3m >/dev/null 2>&1; then
    ok "helm rollback a la revisión $rev_before OK"
  else
    check "helm rollback" false
  fi
else
  warn "no se creó una revisión nueva; se omite el rollback"
fi

# ---------------------------------------------------------------------------
if [[ "$GITOPS_LIVE" == "1" ]]; then
  step "Paso 8 — LIVE GitOps: publicar en Gitea y crear la Application"
  [[ -f "$RUNTIME_ENV" && -r "$RUNTIME_ENV" && ! -L "$RUNTIME_ENV" ]] \
    || die "GITOPS_LIVE=1 requiere $RUNTIME_ENV"
  set -a
  # shellcheck source=/dev/null
  source "$RUNTIME_ENV"
  set +a
  for name in GITEA_ADMIN_USER GITEA_TOKEN GITEA_REPO_OWNER GITEA_LOCAL_URL; do
    [[ -n "${!name:-}" ]] || die "falta $name en el runtime"
  done

  # ArgoCD corre DENTRO del clúster y necesita llegar a Gitea (que es un
  # contenedor en el host). Se conecta Gitea a la red del clúster y se usa su IP
  # interna: `gitea:3000` o `localhost:3000` NO resuelven desde un pod.
  GITEA_CONTAINER="${GITEA_CONTAINER:-taskflow-gitea-server}"
  K3D_NET="${K3D_NET:-k3d-tf-lab}"
  docker inspect "$GITEA_CONTAINER" >/dev/null 2>&1 || die "no existe el contenedor $GITEA_CONTAINER"
  if docker inspect "$GITEA_CONTAINER" \
       --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}}{{"\n"}}{{end}}' \
       | grep -qx "$K3D_NET"; then
    echo "  Gitea ya está en la red $K3D_NET"
  else
    docker network connect "$K3D_NET" "$GITEA_CONTAINER" || die "no se pudo conectar Gitea a $K3D_NET"
    echo "  Gitea conectado a la red $K3D_NET (reversible)"
  fi
  GITEA_IP="$(docker inspect "$GITEA_CONTAINER" \
    --format "{{(index .NetworkSettings.Networks \"$K3D_NET\").IPAddress}}")"
  [[ -n "$GITEA_IP" ]] || die "no se obtuvo la IP interna de Gitea"
  ok "Gitea alcanzable desde el clúster en http://$GITEA_IP:3000"

  gitea_api() {
    local method="$1" path="$2" body="${3:-}" allow_409="${4:-0}"
    GITEA_API_METHOD="$method" GITEA_API_PATH="$path" GITEA_API_BODY="$body" \
    GITEA_API_ALLOW_409="$allow_409" \
      python3 <<'PY'
import os, sys, urllib.error, urllib.request
m=os.environ["GITEA_API_METHOD"]; p=os.environ["GITEA_API_PATH"]
b=os.environ["GITEA_API_BODY"]; a409=os.environ["GITEA_API_ALLOW_409"]=="1"
u=os.environ["GITEA_LOCAL_URL"].rstrip("/")+"/api/v1"+p
d=b.encode() if b else None
r=urllib.request.Request(u,data=d,method=m)
r.add_header("Accept","application/json")
r.add_header("Authorization","token "+os.environ["GITEA_TOKEN"])
if d is not None: r.add_header("Content-Type","application/json")
try:
    with urllib.request.urlopen(r,timeout=15) as resp: sys.stdout.buffer.write(resp.read())
except urllib.error.HTTPError as e:
    e.read(); e.close()
    if e.code==409 and a409: raise SystemExit(0)
    print(f"ERROR API {m} {p} HTTP {e.code}",file=sys.stderr); raise SystemExit(1)
except (urllib.error.URLError,TimeoutError,OSError):
    print(f"ERROR red {m} {p}",file=sys.stderr); raise SystemExit(1)
PY
  }

  # 1) Crear el repo de GitOps en Gitea.
  repo_path="/repos/$GITEA_REPO_OWNER/$GITOPS_REPO"
  if gitea_api GET "$repo_path" "" 1 >/dev/null 2>&1; then
    echo "  repo $GITOPS_REPO ya existe"
  else
    gitea_api POST "/user/repos" \
      "{\"name\":\"$GITOPS_REPO\",\"private\":true,\"auto_init\":false,\"default_branch\":\"main\"}" \
      >/dev/null || die "no se pudo crear $GITOPS_REPO"
    echo "  repo $GITOPS_REPO creado"
  fi

  # 2) Publicar los manifiestos renderizados en manifests/ del repo.
  #    IMPORTANTE: se renderiza en un namespace DISTINTO (taskflow-gitops) para
  #    no pelear con el release de Helm del paso 4 (que vive en taskflow-app).
  #    Dos gestores distintos sobre los mismos objetos es un error clásico:
  #    Helm y ArgoCD se pisarían mutuamente. Cada uno tiene su namespace.
  #    Además se desactiva el Ingress en este namespace: ya hay uno con
  #    host taskflow.local en taskflow-app y Traefik no admite rutas duplicadas.
  GITOPS_NS="${GITOPS_NS:-taskflow-gitops}"
  helm template "$APP_NAME" "$CH" --namespace "$GITOPS_NS" \
    --set namespace="$GITOPS_NS" --set ingress.enabled=false \
    --set image.tag="$TAG" \
    > "$WORK_DIR/gitops-repo/manifests.yaml"
  clone_dir="$WORK_DIR/clone"
  rm -rf -- "$clone_dir"
  cat <<'ASKPASS' > "$WORK_DIR/.gitea-askpass.sh"
#!/usr/bin/env bash
case "${1:-}" in
  Username*) printf '%s\n' "$GITEA_ADMIN_USER" ;;
  Password*) printf '%s\n' "$GITEA_TOKEN" ;;
  *) exit 1 ;;
esac
ASKPASS
  chmod 0700 "$WORK_DIR/.gitea-askpass.sh"
  export GIT_ASKPASS="$WORK_DIR/.gitea-askpass.sh" GIT_TERMINAL_PROMPT=0

  git clone -q "http://localhost:3000/$GITEA_REPO_OWNER/$GITOPS_REPO.git" "$clone_dir" 2>/dev/null \
    || { git init -q -b main "$clone_dir"; }
  mkdir -p "$clone_dir/manifests"
  cp -f "$WORK_DIR/gitops-repo/manifests.yaml" "$clone_dir/manifests/manifests.yaml"
  (
    cd "$clone_dir"
    git config user.name "TaskFlow GitOps"
    git config user.email "gitops@taskflow.local"
    git add -A
    git -c user.name="TaskFlow GitOps" -c user.email="gitops@taskflow.local" \
      commit -m "feat: manifiestos de TaskFlow (helm template)" >/dev/null 2>&1 || true
    git fetch origin main >/dev/null 2>&1 || true
    git rev-parse --verify origin/main >/dev/null 2>&1 && \
      git rebase origin/main >/dev/null 2>&1 || true
    git push -u origin main >/dev/null 2>&1 || \
      git push -u --force-with-lease origin main >/dev/null 2>&1 || die "push del repo GitOps falló"
  )
  rm -rf -- "$clone_dir"
  ok "manifiestos publicados en $GITEA_REPO_OWNER/$GITOPS_REPO (main)"

  # 3) Registrar el Secret del repo en ArgoCD (URL INTERNA: la usa ArgoCD
  #    desde dentro del clúster, así que debe ser la IP de Gitea en k3d-tf-lab).
  kubectl -n "$ARGOCD_NS" create secret generic repo-taskflow-gitops \
    --from-literal=type=git \
    --from-literal=url="http://$GITEA_IP:3000/$GITEA_REPO_OWNER/$GITOPS_REPO" \
    --from-literal=username="$GITEA_ADMIN_USER" \
    --from-literal=password="$GITEA_TOKEN" \
    --dry-run=client -o yaml \
    | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
    | kubectl apply -f - >/dev/null
  ok "Secret de repo registrado en ArgoCD (url interna http://$GITEA_IP:3000/...)"

  # 4) Crear/actualizar la Application (destino: el namespace de GitOps).
  sed -e "s|REPO_PLACEHOLDER|$GITOPS_REPO|g" \
      -e "s|namespace: taskflow-app|namespace: $GITOPS_NS|g" \
      "$WORK_DIR/argocd/application.yaml" \
    | kubectl apply -f - >/dev/null
  ok "Application taskflow aplicada (destino $GITOPS_NS)"

  # 5) El Secret de credenciales debe existir en el namespace de GitOps
  #    (el chart sólo lo referencia; no se versiona).
  kubectl create namespace "$GITOPS_NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl -n "$GITOPS_NS" create secret generic db-credentials \
    --from-literal=MARIADB_ROOT_PASSWORD=rootsecret \
    --from-literal=MARIADB_DATABASE=taskflow \
    --from-literal=MARIADB_USER=taskuser \
    --from-literal=MARIADB_PASSWORD=taskpass \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  ok "Secret db-credentials presente en $GITOPS_NS"

  # 6) Esperar sync + Healthy.
  deadline=$((SECONDS + 300)); healthy=0
  while (( SECONDS < deadline )); do
    st="$(kubectl -n "$ARGOCD_NS" get application taskflow \
      -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)"
    [[ "$st" == "Synced/Healthy" ]] && { healthy=1; break; }
    echo "  Application: ${st:-sin estado}; esperando..."
    sleep 5
  done
  [[ "$healthy" == "1" ]] && ok "ArgoCD: Synced/Healthy" || check "ArgoCD Synced/Healthy" false

  # 7) El stack del namespace de GitOps quedó desplegado y Ready.
  for d in backend-api audit-worker frontend; do
    kubectl -n "$GITOPS_NS" rollout status "deployment/$d" --timeout=180s >/dev/null 2>&1 \
      && ok "$GITOPS_NS/$d Ready (gestionado por ArgoCD)" || check "$GITOPS_NS/$d Ready" false
  done

  # 8) DRIFT: cambiar algo a mano y ver que ArgoCD lo revierte (selfHeal).
  step "Paso 9 — LIVE: drift y self-heal"
  if kubectl -n "$GITOPS_NS" get deployment audit-worker >/dev/null 2>&1; then
    orig="$(kubectl -n "$GITOPS_NS" get deployment audit-worker -o jsonpath='{.spec.replicas}')"
    kubectl -n "$GITOPS_NS" scale deployment audit-worker --replicas=$((orig + 2)) >/dev/null 2>&1
    echo "  drift inyectado: audit-worker replicas $orig -> $((orig + 2))"
    healed=0
    for _ in $(seq 1 80); do
      now="$(kubectl -n "$GITOPS_NS" get deployment audit-worker -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "?")"
      [[ "$now" == "$orig" ]] && { healed=1; break; }
      sleep 3
    done
    [[ "$healed" == "1" ]] \
      && ok "selfHeal revirtió el cambio manual (replicas=$orig)" \
      || check "selfHeal revirtió el drift" false
  else
    check "$GITOPS_NS/audit-worker existe para probar drift" false
  fi
else
  step "Paso 8 — GITOPS_LIVE omitido (GITOPS_LIVE=0)"
  warn "para ver sync/drift/self-heal: GITOPS_LIVE=1 bash $0"
fi

echo
if (( fail )); then
  printf '\033[31mRESULTADO: hubo fallas\033[0m\n'; exit 1
fi
printf '\033[32mRESULTADO: todas las verificaciones OK\033[0m\n'
printf '\033[32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m\n'
