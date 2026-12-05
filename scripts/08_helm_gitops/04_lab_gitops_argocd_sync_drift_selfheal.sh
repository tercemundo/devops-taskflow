#!/usr/bin/env bash
# ============================================================================
# LAB 04 — GitOps con ArgoCD: instalación, Application, sync, drift y self-heal
# Módulo: 08_helm_gitops
#
# Genera el escenario GitOps en /tmp/lab-infra-gitops y deja TODO listo para
# practicar:
#   . ArgoCD instalado con Helm en el namespace taskflow-argocd
#   . AppProject "default" (necesario si se instala sin el server)
#   . Repo git en el Gitea local con manifiestos (namespace + ConfigMap)
#   . Secret de credenciales del repo y una Application declarativa
#
# El generador NO sincroniza: eso lo hace el ejercicio (o las respuestas) para
# poder observar el ciclo. El estado deseado vive en Git; el cluster converge.
#
# Infraestructura: usa el Gitea del módulo 06 (sólo crea un repo nuevo y lo
# borra en el cleanup) y el cluster k3d existente. Conecta el contenedor de
# Gitea a la red del cluster si aún no está (reversible, idempotente), porque
# ArgoCD debe clonar el repo desde dentro del cluster.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-gitops"
EXPECTED_WORK_DIR="/tmp/lab-infra-gitops"
OWNER="04_lab_gitops_argocd_sync_drift_selfheal"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
ARGOCD_NS="taskflow-argocd"
APP_NS="taskflow-gitops-app"
APP_NAME="taskflow-gitops-demo"
GITEA_CONTAINER="taskflow-gitea-server"
GITEA_ENV="$TOOLS_DIR/gitea-runtime/gitea.env"
K3D_NET="k3d-tf-lab"
REPO_NAME="taskflow-gitops-lab"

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
step "Verificar toolchain (helm, kubectl, kubectl, git, curl)"
for bin in helm kubectl git curl; do
  command -v "$bin" >/dev/null 2>&1 || die "falta $bin en el PATH"
done
[[ -n "${KUBECONFIG:-}" ]] || die "falta KUBECONFIG"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
printf '  %s\n' "$(helm version --short)"
printf '  %s\n' "$(kubectl version --client 2>/dev/null | head -1)"

# --- Gitea: credenciales y conectividad -------------------------------------
step "Preparar conectividad cluster → Gitea"
[[ -f "$GITEA_ENV" ]] || die "falta $GITEA_ENV (levantá el stack con scripts/06_cicd/00_setup_gitea_local.sh)"
command -v docker >/dev/null 2>&1 || die "falta docker"
docker inspect "$GITEA_CONTAINER" >/dev/null 2>&1 || die "el contenedor $GITEA_CONTAINER no existe"

# Conectar el contenedor de Gitea a la red del cluster si aún no lo está.
# Es idempotente y no cambia los puertos publicados del contenedor.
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

# La API se consulta desde el host (localhost:3000). El token nunca se imprime.
api_code="$(curl -s -o /dev/null -w '%{http_code}' \
  -H "Authorization: token $GITEA_TOKEN" http://localhost:3000/api/v1/version)"
[[ "$api_code" == "200" ]] || die "la API de Gitea no responde (HTTP $api_code)"
echo "  API de Gitea OK (usuario: $GITEA_USER)"

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/manifests "$WORK_DIR"/state
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Manifiestos: el ESTADO DESEADO vive en Git ------------------------------
cat <<EOF > manifests/namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: $APP_NS
  labels:
    managed-by: argocd
    lab: gitops
EOF

cat <<'EOF' > manifests/configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: gitops-app-config
  labels:
    managed-by: argocd
data:
  # Este valor es el "estado deseado": si alguien lo cambia en el cluster,
  # ArgoCD lo revierte (self-heal). Para cambiarlo de verdad: commit en Git.
  version: "1"
  entorno: lab
EOF

cat <<'EOF' > manifests/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: gitops-app
  labels:
    app.kubernetes.io/name: gitops-app
    managed-by: argocd
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: gitops-app
  template:
    metadata:
      labels:
        app.kubernetes.io/name: gitops-app
    spec:
      containers:
        - name: app
          image: nginx:1.25-alpine
          ports:
            - name: http
              containerPort: 80
          envFrom:
            - configMapRef:
                name: gitops-app-config
EOF

cat <<EOF > application.yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: $APP_NAME
  namespace: $ARGOCD_NS
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  source:
    repoURL: http://$GITEA_IP:3000/$GITEA_USER/$REPO_NAME
    targetRevision: main
    path: manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: $APP_NS
  syncPolicy:
    automated:
      prune: true      # borra lo que ya no está en Git
      selfHeal: true   # revierte cambios hechos a mano en el cluster
    syncOptions:
      - CreateNamespace=true
      - PruneLast=true
    retry:
      limit: 5
      backoff:
        duration: 5s
        factor: 2
        maxDuration: 1m
EOF

# --- Instalar ArgoCD con Helm -----------------------------------------------
step "Instalar ArgoCD en el namespace $ARGOCD_NS"
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null 2>&1 || true

# Instalación liviana y determinista: sin server/UI (se verifica por CRDs),
# sin Dex ni notifications, y reconciliación cada 30s para ver el ciclo rápido.
helm upgrade --install argocd argo/argo-cd \
  --namespace "$ARGOCD_NS" --create-namespace \
  --set server.enabled=false \
  --set applicationSet.enabled=false \
  --set notifications.enabled=false \
  --set dex.enabled=false \
  --set redis.exporter.enabled=false \
  --set "configs.params.timeout\\.reconciliation=30s" \
  --wait --timeout 10m >/dev/null

kubectl get pods -n "$ARGOCD_NS" 2>/dev/null | sed 's/^/  /'
echo "  ArgoCD instalado"

# --- AppProject default ------------------------------------------------------
step "Crear el AppProject default"
cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: default
  namespace: $ARGOCD_NS
spec:
  description: Proyecto por defecto del lab de GitOps
  sourceRepos:
    - '*'
  destinations:
    - namespace: '*'
      server: '*'
  clusterResourceWhitelist:
    - group: '*'
      kind: '*'
EOF
echo "  AppProject default creado"

# --- Repo en Gitea con los manifiestos --------------------------------------
step "Crear el repo $GITEA_USER/$REPO_NAME en Gitea con los manifiestos"
create_code="$(curl -s -o /dev/null -w '%{http_code}' -X POST \
  -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d "{\"name\":\"$REPO_NAME\",\"private\":false,\"auto_init\":true,\"default_branch\":\"main\"}" \
  "http://localhost:3000/api/v1/user/repos")"
case "$create_code" in
  201) echo "  repo creado" ;;
  409) echo "  el repo ya existía; se reutiliza" ;;
  *)   die "no se pudo crear el repo en Gitea (HTTP $create_code)" ;;
esac

# El token va en la URL del clone: no se imprime y no queda en ningún archivo.
clone_dir="$WORK_DIR/state/repo"
rm -rf -- "$clone_dir"
if ! git clone -q "http://$GITEA_USER:$GITEA_TOKEN@localhost:3000/$GITEA_USER/$REPO_NAME.git" \
     "$clone_dir" 2>/dev/null; then
  die "no se pudo clonar el repo de Gitea"
fi
mkdir -p "$clone_dir/manifests"
cp -- manifests/*.yaml "$clone_dir/manifests/"
(
  cd "$clone_dir"
  git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" add -A
  git -c user.name="lab-gitops" -c user.email="lab@taskflow.local" \
    commit -qm "manifiestos del lab de GitOps" || true
  git push -q origin main 2>/dev/null || true
)
# Se borra el clon con el token embebido en .git/config.
rm -rf -- "$clone_dir"
echo "  manifiestos publicados en $GITEA_USER/$REPO_NAME (main)"

# --- Secret de credenciales del repo ----------------------------------------
step "Registrar las credenciales del repo en ArgoCD"
kubectl -n "$ARGOCD_NS" create secret generic gitops-repo-creds \
  --from-literal=type=git \
  --from-literal=url="http://$GITEA_IP:3000/$GITEA_USER/$REPO_NAME" \
  --from-literal=username="$GITEA_USER" \
  --from-literal=password="$GITEA_TOKEN" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f - >/dev/null
echo "  credenciales registradas (el token no se imprime)"

cat <<EOF > .gitignore
state/*.log
state/repo/
EOF

cat <<EOF
=================================================================
ESCENARIO GITOPS LISTO EN: $WORK_DIR
CONSIGNA (GitOps: sync, drift, self-heal y prune):
1. Desplegá la Application declarativa:
   cd $WORK_DIR
   kubectl apply -f application.yaml
   kubectl get application -n $ARGOCD_NS $APP_NAME -o wide
2. Esperá el sync automático y verificá el estado:
   kubectl get application -n $ARGOCD_NS $APP_NAME \\
     -o jsonpath='{.status.sync.status} {.status.health.status}{"\\n"}'
   kubectl get all -n $APP_NS
3. DRIFT: cambiá el cluster a mano y mirá cómo se revierte:
   kubectl patch cm gitops-app-config -n $APP_NS --type merge \\
     -p '{"data":{"version":"99-manual"}}'
   kubectl get cm gitops-app-config -n $APP_NS -o jsonpath='{.data.version}'   # 99-manual
   sleep 45
   kubectl get cm gitops-app-config -n $APP_NS -o jsonpath='{.data.version}'   # 1 (self-heal)
4. CAMBIO REAL: commit en Git y esperá el sync:
   git clone http://localhost:3000/$GITEA_USER/$REPO_NAME.git /tmp/repo \\
     && sed -i 's/version: "1"/version: "2"/' /tmp/repo/manifests/configmap.yaml \\
     && cd /tmp/repo && git -c user.name=lab -c user.email=lab@local commit -qam v2 \\
     && git push origin main
5. Validación completa con respuestas:
   bash soluciones/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.answers.sh
El lab crea SÓLO los namespaces $ARGOCD_NS y $APP_NS y un repo en Gitea.
Cleanup (borra app, repo, ArgoCD y namespaces):
GITOPS_CLEANUP_CONFIRM=taskflow-gitops bash cleanup/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.cleanup.sh
=================================================================
EOF
