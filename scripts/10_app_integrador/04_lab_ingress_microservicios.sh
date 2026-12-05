#!/usr/bin/env bash
# ============================================================================
# LAB 04 — Exponer los microservicios por Ingress (Traefik) y enrutado por path
# Módulo: 10_app_integrador
#
# Toma el stack base del lab 03 (ya desplegado) y agrega la capa de exposición:
#   . ingress.yaml: Ingress con ingressClassName 'traefik' para taskflow.local
#   . un Ingress ADICIONAL que enruta /audit/ directo al audit-worker (segundo
#     microservicio), demostrando enrutado por path a servicios distintos.
#   . expose.sh: aplica los Ingress y muestra la URL real del host
#
# NO aplica nada: eso lo hace la answers. Requiere el lab 03 desplegado.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-app-ingress"
EXPECTED_WORK_DIR="/tmp/lab-app-ingress"
OWNER="04_lab_ingress_microservicios"
REPO="/home/devops/devops-taskflow"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="taskflow-app"
HOST="taskflow.local"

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

step "Verificar toolchain y manifiestos"
command -v kubectl >/dev/null 2>&1 || export PATH="$TOOLS_DIR/bin:$PATH"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
kubectl get ingressclass traefik >/dev/null 2>&1 || die "no existe ingressClass traefik"
[[ -f "$REPO/app/k8s/ingress.yaml" ]] || die "falta app/k8s/ingress.yaml"
echo "  kubectl e ingressClass traefik OK"

step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"

# El Ingress del frontend viene del repo (capa de exposición).
cp -f "$REPO/app/k8s/ingress.yaml" "$WORK_DIR/ingress-frontend.yaml"

step "Escribir el Ingress del audit-worker (enrutado por path)"
cat <<'EOS' > "$WORK_DIR/ingress-audit.yaml"
# Segundo microservicio expuesto por el MISMO host, en una ruta distinta.
# El audit-worker no tiene SPA: expone una API. Enrutar /audit -> :8001
# demuestra que un Ingress puede repartir un host entre varios Services por
# path (no todo va al frontend).
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: taskflow-audit
  namespace: taskflow-app
  labels:
    taskflow.io/lab-owner: 10_app_integrador
  annotations:
    # Traefik: quitar el prefijo /audit antes de mandar al backend, para que
    # el audit-worker reciba /events y /health/live como los define.
    traefik.ingress.kubernetes.io/router.middlewares: taskflow-app-strip-audit@kubernetescrd
spec:
  ingressClassName: traefik
  rules:
    - host: taskflow.local
      http:
        paths:
          - path: /audit
            pathType: Prefix
            backend:
              service:
                name: audit-worker
                port:
                  number: 8001
---
apiVersion: traefik.io/v1alpha1
kind: Middleware
metadata:
  name: strip-audit
  namespace: taskflow-app
  labels:
    taskflow.io/lab-owner: 10_app_integrador
spec:
  stripPrefix:
    prefixes:
      - /audit
EOS

step "Escribir expose.sh (aplica y muestra la URL real)"
cat <<'EOS' > "$WORK_DIR/expose.sh"
#!/usr/bin/env bash
# Aplica los dos Ingress y descubre por qué puerto del host sirve Traefik.
set -euo pipefail
TOOLS_DIR="${TOOLS_DIR:-/home/devops/devops-taskflow-tools}"
export PATH="$TOOLS_DIR/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="${HOST:-taskflow.local}"

kubectl apply -f "$HERE/ingress-frontend.yaml"
kubectl apply -f "$HERE/ingress-audit.yaml"

echo
echo "Ingress publicados:"
kubectl -n taskflow-app get ingress

# El puerto del host que publica Traefik (k3d lo mapea a 80 del serverlb).
PORT="$(docker ps --filter name=k3d-tf-lab-serverlb --format '{{.Ports}}' \
  | grep -oE '0\.0\.0\.0:[0-9]+->80/tcp' | sed -E 's/.*:([0-9]+)->80.*/\1/' | head -1)"
PORT="${PORT:-18082}"
echo
echo "Traefik expone en el host: http://127.0.0.1:$PORT  (Host: $HOST)"
echo "Probá:"
echo "  curl -s -H 'Host: $HOST' http://127.0.0.1:$PORT/"
echo "  curl -s -H 'Host: $HOST' http://127.0.0.1:$PORT/api/tasks"
echo "  curl -s -H 'Host: $HOST' http://127.0.0.1:$PORT/audit/health/live"
EOS
chmod 0750 "$WORK_DIR/expose.sh"

cat <<EOF

=================================================================
LAB 04 (INGRESS) LISTO EN: $WORK_DIR
Host: $HOST
Ingress: frontend (/) + audit-worker (/audit)

CONSIGNA:
1. Aplicar los Ingress (requiere el lab 03 desplegado):
   $WORK_DIR/expose.sh

2. Probar por el host (sin tocar /etc/hosts, usando el header Host):
   PORT=\$(docker ps --filter name=k3d-tf-lab-serverlb --format '{{.Ports}}' \\
     | grep -oE '0\\.0\\.0\\.0:[0-9]+->80/tcp' | sed -E 's/.*:([0-9]+)->80.*/\\1/' | head -1)
   curl -s -H 'Host: $HOST' http://127.0.0.1:\${PORT:-18082}/
   curl -s -H 'Host: $HOST' http://127.0.0.1:\${PORT:-18082}/api/tasks
   curl -s -H 'Host: $HOST' http://127.0.0.1:\${PORT:-18082}/audit/health/live

3. Validación completa:
   bash $REPO/soluciones/10_app_integrador/04_lab_ingress_microservicios.answers.sh

Cleanup (borra sólo los Ingress de este lab):
   APP_CLEANUP_CONFIRM=$WORK_DIR \\
     bash $REPO/cleanup/10_app_integrador/04_lab_ingress_microservicios.cleanup.sh
=================================================================
EOF
