#!/usr/bin/env bash
# ============================================================================
# LAB 03 — Desplegar el stack completo en Kubernetes (sin Ingress todavía)
# Módulo: 08_app_integrador
#
# Genera en /tmp/lab-app-k8s:
#   . core.yaml: Namespace, ConfigMap, Secret, MariaDB (StatefulSet), los tres
#     Deployments y sus Services. Todavía SIN Ingress: se accede por port-forward
#     o desde dentro del clúster.
#   . deploy.sh: aplica core.yaml con el tag pedido y espera readiness real.
#
# NO aplica nada en el clúster: eso lo hace la answers (o el alumno).
# Requiere el lab 02 hecho (imágenes en el registry).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-app-k8s"
EXPECTED_WORK_DIR="/tmp/lab-app-k8s"
OWNER="03_lab_despliegue_k8s"
REPO="/home/devops/devops-taskflow"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
REGISTRY_INTERNAL="taskflow-cicd-registry:5000"
NS="taskflow-app"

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

step "Verificar toolchain y manifiestos del repo"
command -v kubectl >/dev/null 2>&1 || export PATH="$TOOLS_DIR/bin:$PATH"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
[[ -f "$REPO/app/k8s/core.yaml" ]] || die "falta app/k8s/core.yaml en el repo"
echo "  kubectl: $(kubectl version --client 2>/dev/null | head -1)"

step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cp -f "$REPO/app/k8s/core.yaml" "$WORK_DIR/core.yaml"

step "Escribir deploy.sh (aplica core.yaml y espera readiness)"
cat <<'EOS' > "$WORK_DIR/deploy.sh"
#!/usr/bin/env bash
# Aplica el stack base y espera a que TODO esté Ready. Un deploy que "aplica" y
# no verifica no es un deploy: es una ilusión. Falla si algo no llega a Ready.
set -euo pipefail
TOOLS_DIR="${TOOLS_DIR:-/home/devops/devops-taskflow-tools}"
# kubectl vive en el directorio de herramientas del curso, que puede no estar en
# el PATH de una shell no interactiva.
export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: falta kubectl" >&2; exit 1; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NS="${NS:-taskflow-app}"
TAG="${TAG:-1.0.0}"
# Nombre con el que los nodos resuelven el registry. NO localhost/127.0.0.1:
# dentro de un pod eso apunta al propio pod, no al registry del host.
REGISTRY="${REGISTRY:-taskflow-cicd-registry:5000}"

# 1) El manifiesto base (Namespace incluido).
kubectl apply -f "$HERE/core.yaml"

# 2) Secret con las credenciales (idempotente). En el repo el Secret NO va
#    escrito en el manifiesto: se crea aparte para no versionar contraseñas.
kubectl create secret generic db-credentials -n "$NS" \
  --from-literal=MARIADB_ROOT_PASSWORD=rootsecret \
  --from-literal=MARIADB_DATABASE=taskflow \
  --from-literal=MARIADB_USER=taskuser \
  --from-literal=MARIADB_PASSWORD=taskpass \
  --dry-run=client -o yaml | kubectl apply -f -

# 3) Se apunta cada Deployment al tag pedido.
kubectl set image deployment/backend-api  backend-api=$REGISTRY/taskflow-api:$TAG   -n "$NS" >/dev/null
kubectl set image deployment/audit-worker audit-worker=$REGISTRY/taskflow-audit:$TAG -n "$NS" >/dev/null
kubectl set image deployment/frontend     frontend=$REGISTRY/taskflow-web:$TAG      -n "$NS" >/dev/null

# 4) Se espera readiness real, no sólo "objeto creado".
kubectl rollout status statefulset/mariadb   -n "$NS" --timeout=300s
kubectl rollout status deployment/backend-api -n "$NS" --timeout=300s
kubectl rollout status deployment/audit-worker -n "$NS" --timeout=300s
kubectl rollout status deployment/frontend   -n "$NS" --timeout=300s
echo "OK: todo desplegado y Ready"
EOS
chmod 0750 "$WORK_DIR/deploy.sh"

step "Escribir smoke.sh (prueba de punta a punta por port-forward)"
cat <<'EOS' > "$WORK_DIR/smoke.sh"
#!/usr/bin/env bash
# Sin Ingress todavía: se prueba el flujo real con un port-forward al Service
# del frontend (que hace proxy /api/ -> backend) y se verifica que el evento
# llega al audit-worker.
set -euo pipefail
TOOLS_DIR="${TOOLS_DIR:-/home/devops/devops-taskflow-tools}"
export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
NS="${NS:-taskflow-app}"

# Puerto libre para el port-forward. Los labs comparten máquina y un puerto
# fijo puede estar tomado por un resto de otro lab: el port-forward moriría en
# silencio y el curl de espera respondería contra el servidor ajeno.
free_port() {
  local p
  for p in $(seq "${1:-18100}" "${2:-18200}"); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then
      echo "$p"; return 0
    fi
  done
  return 1
}

PORT="${PORT:-$(free_port 18100 18200)}"

kubectl -n "$NS" port-forward svc/frontend $PORT:8080 >/dev/null 2>&1 &
PF=$!
trap 'kill "$PF" 2>/dev/null || true' EXIT
# Si el port-forward murió (puerto tomado) no se sigue: respondería otro
# servidor y el smoke daría un falso positivo.
for _ in $(seq 1 40); do
  kill -0 "$PF" 2>/dev/null || break
  curl -sf -m 1 "http://127.0.0.1:$PORT/" >/dev/null 2>&1 && break
  sleep 0.25
done
if ! kill -0 "$PF" 2>/dev/null; then
  echo "ERROR: el port-forward al puerto $PORT murió (¿lo ocupa otro lab?)" >&2
  exit 1
fi

echo "- SPA:      $(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/")"
echo "- crear:    $(curl -s -X POST -H 'Content-Type: application/json' \
  -d '{"title":"desde port-forward"}' "http://127.0.0.1:$PORT/api/tasks")"
echo "- listar:   $(curl -s "http://127.0.0.1:$PORT/api/tasks")"
echo "- audit:"
kubectl -n "$NS" logs -l app=audit-worker --tail=5 2>/dev/null | grep AUDIT || echo "  (sin eventos aún)"
EOS
chmod 0750 "$WORK_DIR/smoke.sh"

cat <<EOF

=================================================================
LAB 03 (K8S BASE) LISTO EN: $WORK_DIR
Namespace: $NS
Registry (dentro del clúster): $REGISTRY_INTERNAL

CONSIGNA:
1. Desplegar el stack base (sin Ingress):
   TAG=\$(git -C $REPO rev-parse --short HEAD) $WORK_DIR/deploy.sh

2. Ver el estado:
   kubectl get pods,svc -n $NS
   kubectl get endpoints -n $NS

3. Probar el flujo con port-forward (sin Ingress):
   $WORK_DIR/smoke.sh

4. Validación completa:
   bash $REPO/08/soluciones/03_lab_despliegue_k8s.answers.sh

Cleanup:
   APP_CLEANUP_CONFIRM=$NS \\
     bash $REPO/08/cleanup/03_lab_despliegue_k8s.cleanup.sh
=================================================================
EOF
