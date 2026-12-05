#!/usr/bin/env bash
# ============================================================================
# LAB 01 — Helm: chart propio, lint, template, install, upgrade y rollback
# Módulo: 08_helm_gitops
#
# Genera un chart Helm real en /tmp/lab-infra-helm (Chart.yaml, values.yaml,
# plantillas de Deployment/Service/ConfigMap, _helpers.tpl y NOTES.txt) con
# errores típicos a corregir. NO instala nada en el cluster: eso lo hace el
# ejercicio con helm install/upgrade/rollback en el namespace taskflow-helm.
#
# Requiere: helm + kubectl + un kubeconfig válido. NO toca el cluster, el
# stack de Gitea ni el monitoring desde el generador.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-helm"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm"
OWNER="01_lab_helm_chart_lint_template_install_rollback"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="taskflow-helm"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2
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

# --- Toolchain ---------------------------------------------------------------
step "Verificar toolchain (helm + kubectl + kubeconfig)"
command -v helm >/dev/null 2>&1 || die "falta helm en el PATH (export PATH=$TOOLS_DIR/bin:\$PATH)"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl en el PATH"
[[ -n "${KUBECONFIG:-}" ]] || die "falta KUBECONFIG (export KUBECONFIG=$TOOLS_DIR/kubeconfig)"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde con KUBECONFIG=$KUBECONFIG"
printf '  %s\n' "$(helm version --short 2>/dev/null)"
printf '  %s\n' "$(kubectl version --client 2>/dev/null | head -1)"

# --- Escenario --------------------------------------------------------------
step "Generar el chart en $WORK_DIR/chart"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/chart/templates "$WORK_DIR"/state
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > chart/Chart.yaml
apiVersion: v2
name: taskflow-app
description: Chart de demostración de TaskFlow para el lab de Helm
type: application
version: 0.1.0
appVersion: "1.0.0"
keywords:
  - taskflow
  - demo
maintainers:
  - name: equipo-taskflow
    email: equipo@taskflow.local
EOF

cat <<'EOF' > chart/values.yaml
# Valores por defecto del chart. Se sobreescriben con -f o --set.
replicaCount: 1

image:
  repository: nginx
  tag: "1.25-alpine"
  pullPolicy: IfNotPresent

service:
  type: ClusterIP
  port: 80

config:
  appName: taskflow
  logLevel: info
  featureFlag: "false"

resources:
  requests:
    cpu: 25m
    memory: 32Mi
  limits:
    cpu: 100m
    memory: 64Mi

labels:
  entorno: dev
EOF

cat <<'EOF' > chart/templates/_helpers.tpl
{{/* Nombre base del chart, recortado a 63 chars (límite de label de k8s). */}}
{{- define "taskflow-app.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Nombre completo: release + chart. */}}
{{- define "taskflow-app.fullname" -}}
{{- printf "%s-%s" .Release.Name (include "taskflow-app.name" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Labels comunes a todos los objetos. */}}
{{- define "taskflow-app.labels" -}}
app.kubernetes.io/name: {{ include "taskflow-app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end -}}

{{/* Selector (estable: NO incluye la versión, para no romper upgrades). */}}
{{- define "taskflow-app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "taskflow-app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
EOF

cat <<'EOF' > chart/templates/configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "taskflow-app.fullname" . }}-config
  labels:
    {{- include "taskflow-app.labels" . | nindent 4 }}
data:
  APP_NAME: {{ .Values.config.appName | quote }}
  LOG_LEVEL: {{ .Values.config.logLevel | quote }}
  FEATURE_FLAG: {{ .Values.config.featureFlag | quote }}
EOF

cat <<'EOF' > chart/templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "taskflow-app.fullname" . }}
  labels:
    {{- include "taskflow-app.labels" . | nindent 4 }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      {{- include "taskflow-app.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "taskflow-app.selectorLabels" . | nindent 8 }}
      annotations:
        # Fuerza un rollout cuando cambia la config (checksum del ConfigMap).
        checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}
    spec:
      containers:
        - name: app
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - name: http
              containerPort: 80
              protocol: TCP
          envFrom:
            - configMapRef:
                name: {{ include "taskflow-app.fullname" . }}-config
          resources:
            {{- toYaml .Values.resources | nindent 12 }}
EOF

cat <<'EOF' > chart/templates/service.yaml
apiVersion: v1
kind: Service
metadata:
  name: {{ include "taskflow-app.fullname" . }}
  labels:
    {{- include "taskflow-app.labels" . | nindent 4 }}
spec:
  type: {{ .Values.service.type }}
  selector:
    {{- include "taskflow-app.selectorLabels" . | nindent 4 }}
  ports:
    - name: http
      port: {{ .Values.service.port }}
      targetPort: http
      protocol: TCP
EOF

cat <<'EOF' > chart/templates/NOTES.txt
Gracias por instalar {{ .Chart.Name }} {{ .Chart.Version }} (release: {{ .Release.Name }}).
Namespace: {{ .Release.Namespace }}
Réplicas:  {{ .Values.replicaCount }}
Imagen:    {{ .Values.image.repository }}:{{ .Values.image.tag }}
Servicio:  {{ include "taskflow-app.fullname" . }}:{{ .Values.service.port }}

Comandos útiles:
  helm status {{ .Release.Name }} -n {{ .Release.Namespace }}
  helm get manifest {{ .Release.Name }} -n {{ .Release.Namespace }}
  kubectl get pods -n {{ .Release.Namespace }} -l app.kubernetes.io/instance={{ .Release.Name }}
EOF

# Values por entorno para el ejercicio de upgrade/precedencia.
cat <<'EOF' > values-prod.yaml
# Overrides para el upgrade: más réplicas, otra versión y feature activada.
replicaCount: 2

image:
  tag: "1.27-alpine"

config:
  logLevel: warn
  featureFlag: "true"

labels:
  entorno: prod
EOF

cat <<'EOF' > .gitignore
state/*.log
*.tgz
EOF

cat <<EOF
=================================================================
CHART HELM LISTO EN: $WORK_DIR/chart
CONSIGNA (chart propio, lint, template, install, upgrade y rollback):
1. Inspeccioná la estructura y validá:
   cd $WORK_DIR
   helm lint chart/
   helm template demo chart/ --namespace $NS
   helm template demo chart/ --namespace $NS --set replicaCount=3 | grep -A1 'replicas:'
2. Instalá en un namespace nuevo (lo crea helm):
   helm install demo chart/ --namespace $NS --create-namespace
   helm list -n $NS
   helm get manifest demo -n $NS | head -20
3. Upgrade con values-prod.yaml y mirá el historial:
   helm upgrade demo chart/ -n $NS -f values-prod.yaml
   helm history demo -n $NS
   kubectl get deploy -n $NS -o wide
4. Rollback a la revisión 1 y verificá:
   helm rollback demo 1 -n $NS
   helm history demo -n $NS
5. Validación completa con respuestas:
   REQUIRE_HELM=1 bash soluciones/08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.answers.sh
El lab crea SÓLO el namespace $NS. El cleanup lo elimina con
HELM_CLEANUP_CONFIRM=taskflow-helm. No se toca monitoring ni Gitea.
=================================================================
EOF
