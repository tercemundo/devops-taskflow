#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 01 (06_helm_gitops): chart propio, lint, template,
#           install, upgrade y rollback.
#
# Verifica la estructura del chart, `helm lint`, el render con `helm template`
# (incluida la precedencia de --set), el install en un namespace dedicado con
# pods Running, el upgrade con values-prod.yaml y el rollback a la revisión 1
# (réplicas, imagen y configuración vuelven al estado anterior).
# REQUIRE_HELM=1 exige helm lint sin fallas.
#
# El lab sólo crea el namespace taskflow-helm. Ningún otro namespace, el stack
# de Gitea ni el monitoring se tocan.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../scripts/01_lab_helm_chart_lint_template_install_rollback.sh"
WORK_DIR="/tmp/lab-infra-helm"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm"
OWNER_LABEL="01_lab_helm_chart_lint_template_install_rollback"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="taskflow-helm"
RELEASE="demo"
REQUIRE_HELM="${REQUIRE_HELM:-1}"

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
command -v kubectl >/dev/null 2>&1 || die "falta kubectl en el PATH"
[[ -n "${KUBECONFIG:-}" ]] || die "falta KUBECONFIG"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
cd "$WORK_DIR"
ok "escenario y toolchain listos ($(helm version --short 2>/dev/null))"

# Línea base de releases ajenos: el check de alcance del paso 6 comprueba que
# este lab no los toque. No se puede fijar un número (depende de qué stacks
# tenga la máquina: el módulo 09 instala los suyos en "monitoring"), ni contar
# por nombre de release: el lab 02 usa el mismo "demo" en otro namespace. Se
# compara el conjunto nombre/namespace contra lo que había antes.
MONITORING_ANTES="$(helm list -n monitoring -q 2>/dev/null | wc -l)"
RELEASES_ANTES="$(helm list -A 2>/dev/null | awk 'NR>1 {print $1"/"$2}' | sort)"
ok "línea base: $MONITORING_ANTES releases en monitoring, $(grep -c . <<<"$RELEASES_ANTES" || true) en total"

# ---------------------------------------------------------------------------
# Paso 1 — estructura del chart
# ---------------------------------------------------------------------------
step "Paso 1 — estructura del chart"
check "Chart.yaml con apiVersion v2" grep -Eq '^apiVersion: v2$' chart/Chart.yaml
check "Chart.yaml declara nombre y versión" \
  bash -c 'grep -q "^name: " "$1" && grep -q "^version: " "$1"' _ chart/Chart.yaml
check "values.yaml con image, service, resources y config" \
  bash -c 'grep -q "^image:" "$1" && grep -q "^service:" "$1" && grep -q "^resources:" "$1" && grep -q "^config:" "$1"' \
  _ chart/values.yaml
check "_helpers.tpl define labels y selectorLabels" \
  bash -c 'grep -q "taskflow-app.labels" "$1" && grep -q "taskflow-app.selectorLabels" "$1"' \
  _ chart/templates/_helpers.tpl
check "el selector NO incluye la versión (upgrades seguros)" \
  bash -c '! sed -n "/selectorLabels/,/end -/p" "$1" | grep -q "version"' _ chart/templates/_helpers.tpl
check "deployment usa checksum del ConfigMap (rollout al cambiar config)" \
  grep -Fq 'checksum/config' chart/templates/deployment.yaml
check "deployment declara resources desde values" \
  grep -Fq '.Values.resources | nindent' chart/templates/deployment.yaml
check "service apunta al puerto nombrado http" grep -Fq 'targetPort: http' chart/templates/service.yaml
check "NOTES.txt presente" test -f chart/templates/NOTES.txt
check "values-prod.yaml con 2 réplicas" grep -Eq '^replicaCount: 2$' values-prod.yaml

# ---------------------------------------------------------------------------
# Paso 2 — lint y template (sin tocar el cluster)
# ---------------------------------------------------------------------------
step "Paso 2 — helm lint y helm template"
lint_log="$WORK_DIR/state/helm-lint.log"
set +e
helm lint chart/ >"$lint_log" 2>&1
lint_rc=$?
set -e
grep -E 'linted|linted|ERROR' "$lint_log" | sed 's/^/    /'
if [[ "$REQUIRE_HELM" == "1" ]]; then
  check "helm lint sin charts fallidos" test "$lint_rc" -eq 0
  check "helm lint informa 0 failed" grep -q '0 chart(s) failed' "$lint_log"
else
  warn "REQUIRE_HELM=0: no se exige helm lint"
fi

render_log="$WORK_DIR/state/helm-template.log"
helm template "$RELEASE" chart/ --namespace "$NS" >"$render_log" 2>&1 \
  || { tail -20 "$render_log" | sed 's/^/    /'; die "helm template falló"; }
check "render genera un Deployment" grep -q '^kind: Deployment$' "$render_log"
check "render genera un Service" grep -q '^kind: Service$' "$render_log"
check "render genera el ConfigMap" grep -q '^kind: ConfigMap$' "$render_log"
check "render con 1 réplica por defecto" grep -Eq '^  replicas: 1$' "$render_log"

render3_log="$WORK_DIR/state/helm-template-set3.log"
helm template "$RELEASE" chart/ --namespace "$NS" --set replicaCount=3 >"$render3_log" 2>&1
check "--set replicaCount=3 se refleja en el render" grep -Eq '^  replicas: 3$' "$render3_log"

renderprod_log="$WORK_DIR/state/helm-template-prod.log"
helm template "$RELEASE" chart/ --namespace "$NS" -f values-prod.yaml >"$renderprod_log" 2>&1
check "-f values-prod.yaml renderiza la imagen 1.27-alpine" grep -Fq 'nginx:1.27-alpine' "$renderprod_log"
check "-f values-prod.yaml renderiza FEATURE_FLAG true" grep -Fq 'FEATURE_FLAG: "true"' "$renderprod_log"

# ---------------------------------------------------------------------------
# Paso 3 — install en el namespace dedicado
# ---------------------------------------------------------------------------
step "Paso 3 — helm install en $NS"
# Re-ejecutable: si el release ya existe, se desinstala primero.
if helm status "$RELEASE" -n "$NS" >/dev/null 2>&1; then
  helm uninstall "$RELEASE" -n "$NS" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do
    helm status "$RELEASE" -n "$NS" >/dev/null 2>&1 || break
    sleep 1
  done
fi

install_log="$WORK_DIR/state/helm-install.log"
helm install "$RELEASE" chart/ --namespace "$NS" --create-namespace >"$install_log" 2>&1 \
  || { tail -20 "$install_log" | sed 's/^/    /'; die "helm install falló"; }
grep -E 'STATUS|REVISION' "$install_log" | sed 's/^/    /'
check "el release queda deployed" grep -q 'STATUS: deployed' "$install_log"
check "primera revisión del release" grep -q 'REVISION: 1' "$install_log"
check "el namespace $NS existe" kubectl get ns "$NS" -o name

# Esperar al pod (la imagen ya está cacheada en el nodo).
ready=0
for _ in $(seq 1 60); do
  if kubectl get pods -n "$NS" -l "app.kubernetes.io/instance=$RELEASE" \
       -o jsonpath='{.items[0].status.phase}' 2>/dev/null | grep -q Running; then
    ready=1; break
  fi
  sleep 2
done
check "el pod está Running" test "$ready" -eq 1
kubectl get pods -n "$NS" -l "app.kubernetes.io/instance=$RELEASE" 2>/dev/null | sed 's/^/    /'

# ---------------------------------------------------------------------------
# Paso 4 — upgrade con values-prod.yaml
# ---------------------------------------------------------------------------
step "Paso 4 — helm upgrade con values-prod.yaml"
upgrade_log="$WORK_DIR/state/helm-upgrade.log"
helm upgrade "$RELEASE" chart/ -n "$NS" -f values-prod.yaml >"$upgrade_log" 2>&1 \
  || { tail -20 "$upgrade_log" | sed 's/^/    /'; die "helm upgrade falló"; }
grep -E 'STATUS|REVISION' "$upgrade_log" | sed 's/^/    /'
check "el upgrade queda deployed" grep -q 'STATUS: deployed' "$upgrade_log"
check "el upgrade crea la revisión 2" grep -q 'REVISION: 2' "$upgrade_log"

deploy_json="$(kubectl get deploy -n "$NS" -l "app.kubernetes.io/instance=$RELEASE" -o json 2>/dev/null)"
replicas="$(python3 -c 'import json,sys; d=json.load(sys.stdin)["items"][0]; print(d["spec"]["replicas"])' <<<"$deploy_json" 2>/dev/null || echo 0)"
image="$(python3 -c 'import json,sys; d=json.load(sys.stdin)["items"][0]; print(d["spec"]["template"]["spec"]["containers"][0]["image"])' <<<"$deploy_json" 2>/dev/null || echo '')"
check "el Deployment tiene 2 réplicas tras el upgrade" test "$replicas" = "2"
check "la imagen es nginx:1.27-alpine" test "$image" = "nginx:1.27-alpine"
ok "deployment: replicas=$replicas imagen=$image"

cm_flag="$(kubectl get cm -n "$NS" -l "app.kubernetes.io/instance=$RELEASE" \
  -o jsonpath='{.items[0].data.FEATURE_FLAG}' 2>/dev/null || echo '')"
check "FEATURE_FLAG=true tras el upgrade" test "$cm_flag" = "true"

# ---------------------------------------------------------------------------
# Paso 5 — rollback a la revisión 1
# ---------------------------------------------------------------------------
step "Paso 5 — helm rollback a la revisión 1"
rollback_log="$WORK_DIR/state/helm-rollback.log"
helm rollback "$RELEASE" 1 -n "$NS" >"$rollback_log" 2>&1 \
  || { tail -20 "$rollback_log" | sed 's/^/    /'; die "helm rollback falló"; }
grep -i 'rollback' "$rollback_log" | sed 's/^/    /'
check "rollback informado por helm" grep -qi 'rollback was a success' "$rollback_log"

history_log="$WORK_DIR/state/helm-history.log"
helm history "$RELEASE" -n "$NS" >"$history_log" 2>&1
check "el historial registra 3 revisiones" \
  bash -c 'test "$(grep -cE "^[0-9]+ " "$1")" -ge 3' _ "$history_log"
check "la revisión desplegada es un rollback a la 1" grep -q 'Rollback to 1' "$history_log"

deploy_json="$(kubectl get deploy -n "$NS" -l "app.kubernetes.io/instance=$RELEASE" -o json 2>/dev/null)"
replicas="$(python3 -c 'import json,sys; d=json.load(sys.stdin)["items"][0]; print(d["spec"]["replicas"])' <<<"$deploy_json" 2>/dev/null || echo 0)"
image="$(python3 -c 'import json,sys; d=json.load(sys.stdin)["items"][0]; print(d["spec"]["template"]["spec"]["containers"][0]["image"])' <<<"$deploy_json" 2>/dev/null || echo '')"
check "el rollback devuelve 1 réplica" test "$replicas" = "1"
check "el rollback devuelve la imagen 1.25-alpine" test "$image" = "nginx:1.25-alpine"
cm_flag="$(kubectl get cm -n "$NS" -l "app.kubernetes.io/instance=$RELEASE" \
  -o jsonpath='{.items[0].data.FEATURE_FLAG}' 2>/dev/null || echo '')"
check "el rollback devuelve FEATURE_FLAG=false" test "$cm_flag" = "false"
ok "estado final: replicas=$replicas imagen=$image FEATURE_FLAG=$cm_flag"

# ---------------------------------------------------------------------------
# Paso 6 — guardas de alcance
# ---------------------------------------------------------------------------
step "Paso 6 — guardas de alcance"
check "el release vive sólo en $NS" \
  bash -c 'test "$(helm list -A 2>/dev/null | awk "NR>1 {print \$1\"/\"\$2}" | grep -cx "$1")" = "1"' _ "$RELEASE/$NS"

# El lab agrega SU release; lo que no puede pasar es que desaparezca o cambie
# uno que ya estaba (por ejemplo, el "demo" del lab 02 en otro namespace).
RELEASES_DESPUES="$(helm list -A 2>/dev/null | awk 'NR>1 {print $1"/"$2}' | sort)"
perdidos="$(comm -23 <(printf '%s\n' "$RELEASES_ANTES") <(printf '%s\n' "$RELEASES_DESPUES") || true)"
check "no desapareció ningún release que ya existía" test -z "$perdidos"
[[ -z "$perdidos" ]] || printf '    perdidos: %s\n' "$perdidos"
check "monitoring conserva sus releases (no se tocó)" \
  bash -c 'test "$(helm list -n monitoring -q 2>/dev/null | wc -l)" -ge "$1"' _ "$MONITORING_ANTES"
check "kube-system no quedó con releases de este lab" \
  bash -c '! helm list -n kube-system -q 2>/dev/null | grep -x "$1" >/dev/null' _ "$RELEASE"
check "el chart no contiene secretos ni credenciales" \
  bash -c '! grep -rqiE "password|passwd|token|secret|api[_-]?key" "$1"' _ chart/
check "el .gitignore excluye los paquetes del chart" grep -Fq '*.tgz' .gitignore

if [[ "$fail" -ne 0 ]]; then
  die "al menos una verificación falló"
fi

step "Resultado"
ok "chart, lint, template, install, upgrade y rollback correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
