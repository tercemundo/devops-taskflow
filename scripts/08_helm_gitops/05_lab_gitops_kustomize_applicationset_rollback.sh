#!/usr/bin/env bash
# ============================================================================
# LAB 05 — GitOps con Kustomize, ApplicationSet y rollback por Git
# Módulo: 08_helm_gitops
#
# Genera el escenario en /tmp/lab-infra-kustomize y deja TODO listo para
# practicar el patrón multi-entorno:
#   . Un repo git en el Gitea local con base/ + overlays/{dev,prod}
#   . ArgoCD disponible (lo reutiliza si el lab 04 ya lo instaló) con el
#     controlador de ApplicationSet habilitado
#   . AppProject default y Secret de credenciales del repo
#
# El generador NO crea el ApplicationSet: eso lo hace el ejercicio, para poder
# observar cómo un generador de lista produce una Application por entorno.
#
# El estado deseado vive en Git. El "rollback" es `git revert`, no un comando
# especial de despliegue: eso es justamente lo que el lab demuestra.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-kustomize"
EXPECTED_WORK_DIR="/tmp/lab-infra-kustomize"
OWNER="05_lab_gitops_kustomize_applicationset_rollback"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
ARGOCD_NS="taskflow-argocd"
DEV_NS="taskflow-gitops-dev"
PROD_NS="taskflow-gitops-prod"
APPSET_NAME="kustomize-envs"
GITEA_CONTAINER="taskflow-gitea-server"
GITEA_ENV="$TOOLS_DIR/gitea-runtime/gitea.env"
K3D_NET="k3d-tf-lab"
REPO_NAME="taskflow-gitops-kustomize"
REPO_CREDS="kustomize-repo-creds"
ARGO_CHART_VERSION="${ARGO_CHART_VERSION:-}"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2; exit 1; }
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2; exit 1; }
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2; exit 1; fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2; exit 1; }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- Toolchain --------------------------------------------------------------
step "Verificar toolchain (helm, kubectl, git, curl, docker)"
for bin in helm kubectl git curl docker; do
  command -v "$bin" >/dev/null 2>&1 || die "falta $bin en el PATH"
done
[[ -n "${KUBECONFIG:-}" ]] || die "falta KUBECONFIG"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
printf '  %s\n' "$(helm version --short)"
printf '  %s\n' "$(kubectl version --client 2>/dev/null | head -1)"

# --- Gitea: credenciales y conectividad -------------------------------------
step "Preparar conectividad cluster → Gitea"
[[ -f "$GITEA_ENV" ]] || die "falta $GITEA_ENV (levantá el stack con scripts/06_cicd/00_setup_gitea_local.sh)"
docker inspect "$GITEA_CONTAINER" >/dev/null 2>&1 || die "el contenedor $GITEA_CONTAINER no existe"

if docker inspect "$GITEA_CONTAINER" \
     --format "{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}}{{\"\n\"}}{{end}}" \
     | grep -qx "$K3D_NET"; then
  echo "  el contenedor de Gitea ya está en la red $K3D_NET"
else
  docker network connect "$K3D_NET" "$GITEA_CONTAINER"
  echo "  contenedor de Gitea conectado a la red $K3D_NET (reversible)"
fi
GITEA_IP="$(docker inspect "$GITEA_CONTAINER" \
  --format "{{(index .NetworkSettings.Networks \"$K3D_NET\").IPAddress}}")"
[[ -n "$GITEA_IP" ]] || die "no se pudo obtener la IP de Gitea en la red $K3D_NET"
echo "  Gitea accesible desde el cluster en http://$GITEA_IP:3000"

GITEA_TOKEN="$(grep '^GITEA_TOKEN=' "$GITEA_ENV" | cut -d= -f2-)"
[[ -n "$GITEA_TOKEN" ]] || die "no hay GITEA_TOKEN en $GITEA_ENV"
GITEA_USER="$(grep '^GITEA_ADMIN_USER=' "$GITEA_ENV" | cut -d= -f2- || true)"
GITEA_USER="${GITEA_USER:-taskflow}"

api_code="$(curl -s -o /dev/null -w '%{http_code}' \
  -H "Authorization: token $GITEA_TOKEN" http://localhost:3000/api/v1/version)"
[[ "$api_code" == "200" ]] || die "la API de Gitea no responde (HTTP $api_code)"
echo "  API de Gitea OK (usuario: $GITEA_USER)"

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/state
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Árbol Kustomize: base + dos overlays -----------------------------------
mkdir -p repo-src/base repo-src/overlays/dev repo-src/overlays/prod

cat <<'EOF' > repo-src/base/namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-gitops
  labels:
    managed-by: argocd
EOF

cat <<'EOF' > repo-src/base/configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
  labels:
    managed-by: argocd
data:
  # El overlay sobreescribe este saludo según el entorno.
  greeting: "hola desde la base"
  version: "1"
EOF

cat <<'EOF' > repo-src/base/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
  labels:
    app.kubernetes.io/name: app
    managed-by: argocd
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: app
  template:
    metadata:
      labels:
        app.kubernetes.io/name: app
    spec:
      containers:
        - name: app
          image: nginx:1.25-alpine
          ports:
            - name: http
              containerPort: 80
          envFrom:
            - configMapRef:
                name: app-config
EOF

cat <<'EOF' > repo-src/base/service.yaml
apiVersion: v1
kind: Service
metadata:
  name: app
  labels:
    app.kubernetes.io/name: app
    managed-by: argocd
spec:
  selector:
    app.kubernetes.io/name: app
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF

cat <<'EOF' > repo-src/base/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
# La base NO fija namespace ni sufijo: eso es responsabilidad de cada overlay.
resources:
  - namespace.yaml
  - configmap.yaml
  - deployment.yaml
  - service.yaml
EOF

# Overlay dev: 1 réplica, namespace propio, saludo de desarrollo.
cat <<'EOF' > repo-src/overlays/dev/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: taskflow-gitops-dev
nameSuffix: -dev
resources:
  - ../../base
patches:
  - target:
      kind: ConfigMap
      name: app-config
    patch: |-
      - op: replace
        path: /data/greeting
        value: "hola desde dev"
EOF

# Overlay prod: 2 réplicas, otro saludo y otra etiqueta de versión.
cat <<'EOF' > repo-src/overlays/prod/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: taskflow-gitops-prod
nameSuffix: -prod
resources:
  - ../../base
# Forma moderna de commonLabels. includeSelectors:false deja los selectores
# intactos (si los cambiara, cada sync recrearía los pods sin necesidad).
labels:
  - pairs:
      entorno: prod
    includeSelectors: false
patches:
  - target:
      kind: Deployment
      name: app
    patch: |-
      - op: replace
        path: /spec/replicas
        value: 2
  - target:
      kind: ConfigMap
      name: app-config
    patch: |-
      - op: replace
        path: /data/greeting
        value: "hola desde prod"
EOF

# --- Publicar el repo en Gitea ----------------------------------------------
step "Publicar el repo $GITEA_USER/$REPO_NAME en Gitea"
create_code="$(curl -s -o /dev/null -w '%{http_code}' -X POST \
  -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d "{\"name\":\"$REPO_NAME\",\"private\":false,\"auto_init\":true,\"default_branch\":\"main\"}" \
  "http://localhost:3000/api/v1/user/repos")"
case "$create_code" in
  201) echo "  repo creado" ;;
  409) echo "  el repo ya existía; se resetea al estado base" ;;
  *)   die "no se pudo crear el repo en Gitea (HTTP $create_code)" ;;
esac

clone_dir="$WORK_DIR/state/repo"
rm -rf -- "$clone_dir"
git clone -q "http://$GITEA_USER:$GITEA_TOKEN@localhost:3000/$GITEA_USER/$REPO_NAME.git" \
  "$clone_dir" 2>/dev/null || die "no se pudo clonar el repo de Gitea"

# El repo es EXCLUSIVO de este lab: se deja exactamente igual a repo-src.
# (Se borra el contenido versionado del clon, nunca nada fuera de él.)
find "$clone_dir" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf -- {} +
cp -a repo-src/. "$clone_dir/"
(
  cd "$clone_dir"
  git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" add -A
  git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" \
    commit -qm "escenario base: overlays dev y prod" 2>/dev/null || true
  git push -q --force origin main 2>/dev/null || die "no se pudo hacer push a Gitea"
)
rm -rf -- "$clone_dir"
echo "  base y overlays publicados en $GITEA_USER/$REPO_NAME (main)"

# --- ArgoCD (reutiliza el del lab 04 si existe) -----------------------------
step "Preparar ArgoCD en el namespace $ARGOCD_NS"
if helm status argocd -n "$ARGOCD_NS" >/dev/null 2>&1; then
  echo "  ArgoCD ya estaba instalado (lab 04): se habilitan las piezas del lab 05"
  : > "$WORK_DIR/state/argocd-preexisting"
else
  echo "  ArgoCD no estaba instalado: se instala para este lab"
fi

helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null 2>&1 || true

set_args=(
  --set server.enabled=false
  --set applicationSet.enabled=true
  --set notifications.enabled=false
  --set dex.enabled=false
  --set redis.exporter.enabled=false
  --set "configs.params.timeout\.reconciliation=30s"
)
[[ -n "$ARGO_CHART_VERSION" ]] && set_args+=(--version "$ARGO_CHART_VERSION")

helm upgrade --install argocd argo/argo-cd \
  --namespace "$ARGOCD_NS" --create-namespace \
  "${set_args[@]}" \
  --wait --timeout 10m >/dev/null
kubectl get pods -n "$ARGOCD_NS" 2>/dev/null | sed 's/^/  /'

# El AppProject default no lo crea el server cuando está deshabilitado.
step "Asegurar el AppProject default"
cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: default
  namespace: $ARGOCD_NS
spec:
  description: Proyecto por defecto del lab de Kustomize y ApplicationSet
  sourceRepos:
    - '*'
  destinations:
    - namespace: '*'
      server: '*'
  clusterResourceWhitelist:
    - group: '*'
      kind: '*'
EOF
echo "  AppProject default presente"

# --- Credenciales del repo ---------------------------------------------------
step "Registrar las credenciales del repo en ArgoCD"
kubectl -n "$ARGOCD_NS" create secret generic "$REPO_CREDS" \
  --from-literal=type=git \
  --from-literal=url="http://$GITEA_IP:3000/$GITEA_USER/$REPO_NAME" \
  --from-literal=username="$GITEA_USER" \
  --from-literal=password="$GITEA_TOKEN" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f - >/dev/null
echo "  credenciales registradas (el token no se imprime)"

cat <<'EOF' > .gitignore
state/*.log
state/repo/
EOF

# --- Render local de referencia (sin tocar el cluster) ----------------------
step "Render local de cada overlay (kubectl kustomize)"
for env in dev prod; do
  kubectl kustomize "repo-src/overlays/$env" > "state/render-$env.yaml"
  printf '  %-4s → %s\n' "$env" \
    "$(grep -c '^kind:' "state/render-$env.yaml") objetos, namespace $(grep -m1 '^  namespace:' "state/render-$env.yaml" | awk '{print $2}')"
done

cat <<EOF
=================================================================
ESCENARIO GITOPS + KUSTOMIZE LISTO EN: $WORK_DIR
CONSIGNA (multi-entorno, ApplicationSet y rollback por Git):
1. Renderizá cada overlay y compará qué cambia:
   cd $WORK_DIR
   kubectl kustomize repo-src/overlays/dev  | grep -E 'name:|namespace:|replicas'
   kubectl kustomize repo-src/overlays/prod | grep -E 'name:|namespace:|replicas'
2. Declará un ApplicationSet (generador de lista) que produzca una
   Application por entorno. Guardalo como appset.yaml y aplicalo:
   kubectl apply -f appset.yaml
   kubectl get applicationset -n $ARGOCD_NS
   kubectl get application -n $ARGOCD_NS -l lab=gitops-kustomize
3. Verificá las DOS Applications (ks-dev y ks-prod) en Synced/Healthy y los
   namespaces $DEV_NS / $PROD_NS con sus réplicas (1 y 2).
4. Cambio bueno: subí prod a 3 réplicas en overlays/prod/kustomization.yaml,
   commit y push. Esperá el sync (~10s con refresh forzado).
5. Cambio malo: poné una imagen inexistente en el overlay prod, commit y push.
   Mirá cómo la Application queda Progressing con pods ErrImagePull.
6. ROLLBACK por Git (no hay comando de rollback: se revierte el commit):
   git revert --no-edit HEAD && git push
   La Application vuelve a Synced/Healthy sola.
7. Validación completa con respuestas:
   bash soluciones/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.answers.sh
El lab crea SÓLO ApplicationSet/applications ks-*, los namespaces $DEV_NS y
$PROD_NS, un Secret de credenciales y un repo en Gitea.
Cleanup (borra todo lo anterior):
GITOPS_CLEANUP_CONFIRM=taskflow-kustomize bash cleanup/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.cleanup.sh
=================================================================
EOF
