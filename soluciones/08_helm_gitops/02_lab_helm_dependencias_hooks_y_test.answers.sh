#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 02 (08_helm_gitops): dependencias/subcharts,
#           hooks (pre-install/post-install/test) y helm test.
#
# Verifica: dependencia local por file://, Chart.lock, render del subchart con
# el prefijo del release, propagación de values al subchart (clave = nombre del
# subchart), hooks anotados y ejecutados, y `helm test` en Phase Succeeded.
# REQUIRE_HELM=1 exige helm lint sin fallas.
#
# Sólo usa el namespace taskflow-helm-deps.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATOR="$HERE/../../scripts/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.sh"
WORK_DIR="/tmp/lab-infra-helm-deps"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm-deps"
OWNER_LABEL="02_lab_helm_dependencias_hooks_y_test"
NS="taskflow-helm-deps"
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
  local description="$1"; shift
  if "$@"; then ok "$description"; else printf '    \033[31mFALLA:\033[0m %s\n' "$description"; fail=1; fi
}

# ---------------------------------------------------------------------------
# Paso 0 — escenario y toolchain
# ---------------------------------------------------------------------------
step "Paso 0 — cargar escenario y verificar toolchain"
if [[ ! -f "$WORK_DIR/.taskflow-lab-owner" || ! -f "$WORK_DIR/parent/Chart.yaml" ]]; then
  warn "escenario ausente: se ejecuta el generador local"
  [[ -f "$GENERATOR" ]] || die "no existe el generador: $GENERATOR"
  bash "$GENERATOR" >/dev/null
fi
[[ "$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER_LABEL" ]] \
  || die "la marca de propiedad no coincide"
command -v helm >/dev/null 2>&1 || die "falta helm en el PATH"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl en el PATH"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
cd "$WORK_DIR"
ok "escenario y toolchain listos ($(helm version --short 2>/dev/null))"

# ---------------------------------------------------------------------------
# Paso 1 — declaración de la dependencia y build
# ---------------------------------------------------------------------------
step "Paso 1 — dependencia local y helm dependency build"
check "Chart.yaml declara la dependencia db por file://" \
  bash -c 'grep -q "name: db" "$1" && grep -q "file://charts/db" "$1"' _ parent/Chart.yaml
check "el subchart existe con su propio Chart.yaml" test -f parent/charts/db/Chart.yaml
check "el subchart tiene su propio values.yaml" test -f parent/charts/db/values.yaml

dep_list_log="$WORK_DIR/state/dep-list.log"
helm dependency list parent/ >"$dep_list_log" 2>&1
grep -E '^NAME|^db' "$dep_list_log" | sed 's/^/    /'
check "helm dependency list ve db 0.1.0" grep -Eq '^db[[:space:]]+0\.1\.0' "$dep_list_log"

build_log="$WORK_DIR/state/dep-build.log"
helm dependency build parent/ >"$build_log" 2>&1 \
  || { tail -20 "$build_log" | sed 's/^/    /'; die "helm dependency build falló"; }
grep -i 'saving\|saved' "$build_log" | sed 's/^/    /'
check "Chart.lock generado" test -f parent/Chart.lock
check "Chart.lock fija db 0.1.0" \
  bash -c 'grep -q "name: db" "$1" && grep -q "version: 0.1.0" "$1"' _ parent/Chart.lock
check "Chart.lock incluye el digest" grep -q '^digest: sha256:' parent/Chart.lock
check "el subchart empaquetado está en charts/" test -f parent/charts/db-0.1.0.tgz

# ---------------------------------------------------------------------------
# Paso 2 — render: prefijo del release, propagación y hooks
# ---------------------------------------------------------------------------
step "Paso 2 — helm template: subchart, values y hooks"
if [[ "$REQUIRE_HELM" == "1" ]]; then
  lint_log="$WORK_DIR/state/helm-lint.log"
  set +e; helm lint parent/ >"$lint_log" 2>&1; lint_rc=$?; set -e
  grep -E 'linted|ERROR' "$lint_log" | sed 's/^/    /'
  check "helm lint sin charts fallidos" test "$lint_rc" -eq 0
else
  warn "REQUIRE_HELM=0: no se exige helm lint"
fi

render_log="$WORK_DIR/state/helm-template.log"
helm template "$RELEASE" parent/ --namespace "$NS" >"$render_log" 2>&1 \
  || { tail -20 "$render_log" | sed 's/^/    /'; die "helm template falló"; }

check "render incluye el Secret del subchart" \
  grep -q 'taskflow-umbrella/charts/db/templates/secret.yaml' "$render_log"
check "render incluye el Service del subchart" \
  grep -q 'taskflow-umbrella/charts/db/templates/service.yaml' "$render_log"
check "el subchart hereda el prefijo del release (demo-db)" grep -q 'name: demo-db' "$render_log"
check "render incluye el Deployment del padre" \
  grep -q 'taskflow-umbrella/templates/deployment.yaml' "$render_log"

check "hook pre-install anotado" grep -q 'helm.sh/hook.*pre-install' "$render_log"
check "hook post-install anotado" grep -q 'helm.sh/hook.*post-install' "$render_log"
check "hook de test anotado" grep -q 'helm.sh/hook.*test' "$render_log"
check "el hook pre-install tiene peso negativo (corre primero)" grep -q 'hook-weight.*-5' "$render_log"
check "el hook post-install tiene peso positivo (corre después)" grep -q 'hook-weight.*5' "$render_log"

check "los values del padre se propagan al subchart (dbName)" \
  bash -c 'grep -q "^db:" "$1" && grep -q "dbName: taskflow" "$1"' _ parent/values.yaml
check "el Deployment usa DB_HOST del subchart" grep -q 'name: DB_HOST' "$render_log"
check "el .gitignore protege los paquetes del chart" grep -q '\*.tgz' .gitignore

# ---------------------------------------------------------------------------
# Paso 3 — install con hooks reales
# ---------------------------------------------------------------------------
step "Paso 3 — helm install: los hooks corren solos"
if helm status "$RELEASE" -n "$NS" >/dev/null 2>&1; then
  helm uninstall "$RELEASE" -n "$NS" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do helm status "$RELEASE" -n "$NS" >/dev/null 2>&1 || break; sleep 1; done
fi

install_log="$WORK_DIR/state/helm-install.log"
helm install "$RELEASE" parent/ --namespace "$NS" --create-namespace >"$install_log" 2>&1 \
  || { tail -25 "$install_log" | sed 's/^/    /'; die "helm install falló"; }
grep -E 'STATUS|REVISION' "$install_log" | sed 's/^/    /'
check "el release queda deployed" grep -q 'STATUS: deployed' "$install_log"

check "el ConfigMap del hook pre-install existe" \
  kubectl get cm "${RELEASE}-taskflow-umbrella-preinstall" -n "$NS" -o name
cm_msg="$(kubectl get cm "${RELEASE}-taskflow-umbrella-preinstall" -n "$NS" \
  -o jsonpath='{.data.mensaje}' 2>/dev/null || echo '')"
check "el hook pre-install escribió su mensaje" test -n "$cm_msg"

check "el Secret del subchart existe" kubectl get secret "${RELEASE}-db" -n "$NS" -o name
check "el Service del subchart existe" kubectl get svc "${RELEASE}-db" -n "$NS" -o name

job_state=""
for _ in $(seq 1 60); do
  job_state="$(kubectl get job "${RELEASE}-taskflow-umbrella-postinstall" -n "$NS" \
    -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}' 2>/dev/null || echo '')"
  [[ "$job_state" == "True" ]] && break
  sleep 2
done
check "el Job del hook post-install completó" test "$job_state" = "True"
kubectl get job -n "$NS" 2>/dev/null | sed 's/^/    /'

# ---------------------------------------------------------------------------
# Paso 4 — helm test
# ---------------------------------------------------------------------------
step "Paso 4 — helm test"
# El test usa el manifiesto GUARDADO en la revisión: se asegura que la revisión
# desplegada tenga la versión actual de la plantilla de test.
helm upgrade "$RELEASE" parent/ -n "$NS" >/dev/null 2>&1 || true
# El Job del hook post-upgrade debe terminar antes de correr el test.
for _ in $(seq 1 60); do
  st="$(kubectl get job "${RELEASE}-taskflow-umbrella-postinstall" -n "$NS" \
    -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}' 2>/dev/null || echo '')"
  [[ "$st" == "True" ]] && break
  sleep 2
done

test_log="$WORK_DIR/state/helm-test.log"
set +e
helm test "$RELEASE" -n "$NS" >"$test_log" 2>&1
test_rc=$?
set -e
grep -E 'TEST SUITE|Phase|Error' "$test_log" | sed 's/^/    /'
check "helm test sale con exit 0" test "$test_rc" -eq 0
check "el test queda en Phase Succeeded" grep -q 'Phase:.*Succeeded' "$test_log"

test_logs="$(kubectl logs -n "$NS" "${RELEASE}-taskflow-umbrella-test-connection" 2>/dev/null || echo '')"
printf '%s\n' "$test_logs" | grep -E 'OK:|Comprobando' | sed 's/^/    /'
check "el test resolvió el Service del subchart por FQDN" \
  grep -q 'taskflow-helm-deps.svc.cluster.local' <<<"$test_logs"
check "el test confirma la propagación de dbName" grep -q 'DB configurada: taskflow' <<<"$test_logs"

# ---------------------------------------------------------------------------
# Paso 5 — guardas de alcance
# ---------------------------------------------------------------------------
step "Paso 5 — guardas de alcance"
check "el namespace $NS existe y es el del lab" kubectl get ns "$NS" -o name
check "el Deployment del lab corre en $NS" \
  kubectl get deploy "${RELEASE}-taskflow-umbrella-api" -n "$NS" -o name
check "monitoring sigue intacto" \
  bash -c 'test "$(kubectl get ns monitoring -o name 2>/dev/null | wc -l)" -eq 1'
check "el release del lab no está en monitoring" \
  bash -c '! helm list -n monitoring -q 2>/dev/null | grep -x "$1" >/dev/null' _ "$RELEASE"
check "el release del lab no está en kube-system" \
  bash -c '! helm list -n kube-system -q 2>/dev/null | grep -x "$1" >/dev/null' _ "$RELEASE"
check "el subchart no contiene secretos reales" \
  bash -c '! grep -rqiE "(realsecret|prodpass|changeme!)" "$1"' _ parent/charts/db
check "el password del subchart es un placeholder" grep -q 'placeholder-cambiame' parent/values.yaml

if [[ "$fail" -ne 0 ]]; then die "al menos una verificación falló"; fi

step "Resultado"
ok "dependencias, subchart, hooks y helm test correctos"
printf '\nRESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON\n'
