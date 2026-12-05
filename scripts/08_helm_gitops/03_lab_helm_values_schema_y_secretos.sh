#!/usr/bin/env bash
# ============================================================================
# LAB 03 — Helm: values jerárquicos, values.schema.json y secretos fuera del
#           chart (values cifrados con ansible-vault que se inyectan al vuelo)
# Módulo: 08_helm_gitops
#
# Genera un chart en /tmp/lab-infra-helm-values que valida sus values con
# values.schema.json (helm lint y helm template fallan si el tipo es incorrecto)
# y práctica la precedencia de values en 4 niveles:
#   values.yaml < entorno/dev.yaml < entorno/prod.yaml < --set / -f extra
# Además demuestra el patrón de secretos: el valor sensible NO vive en el chart;
# se guarda cifrado (ansible-vault) y se inyecta al instalar.
#
# Sólo crea el namespace taskflow-helm-values. Cleanup con
# HELM_CLEANUP_CONFIRM=taskflow-helm-values.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-helm-values"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm-values"
OWNER="03_lab_helm_values_schema_y_secretos"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
VENV="$TOOLS_DIR/venvs/ansible"
NS="taskflow-helm-values"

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

step "Verificar toolchain (helm, kubectl, ansible-vault)"
command -v helm >/dev/null 2>&1 || die "falta helm"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl"
[[ -x "$VENV/bin/ansible-vault" ]] || die "falta ansible-vault en $VENV (lo instala el lab 01 de 05_ansible)"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde"
printf '  %s\n' "$(helm version --short)"

step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/chart/templates "$WORK_DIR"/env "$WORK_DIR"/state
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > chart/Chart.yaml
apiVersion: v2
name: taskflow-values
description: Chart con values validados por esquema y secretos fuera del repo
type: application
version: 0.1.0
appVersion: "2.0.0"
EOF

cat <<'EOF' > chart/values.yaml
# Defaults mínimos: pensados para desarrollo, nunca para producción.
environment: dev
replicaCount: 1

image:
  repository: nginx
  tag: "1.25-alpine"

service:
  port: 80

# El schema exige un password de al menos 8 caracteres. El default es un
# PLACEHOLDER explícito: en el lab se sobreescribe con el secreto cifrado.
credentials:
  username: taskflow
  password: "placeholder-no-real"   # se inyecta al instalar (nunca un secreto real)
EOF

cat <<'EOF' > chart/values.schema.json
{
  "$schema": "https://json-schema.org/draft-07/schema#",
  "type": "object",
  "required": ["environment", "replicaCount", "image", "service", "credentials"],
  "additionalProperties": false,
  "properties": {
    "environment": {
      "type": "string",
      "enum": ["dev", "staging", "prod"]
    },
    "replicaCount": {
      "type": "integer",
      "minimum": 1,
      "maximum": 10
    },
    "image": {
      "type": "object",
      "required": ["repository", "tag"],
      "additionalProperties": false,
      "properties": {
        "repository": { "type": "string", "minLength": 3 },
        "tag": { "type": "string", "minLength": 1 }
      }
    },
    "service": {
      "type": "object",
      "required": ["port"],
      "additionalProperties": false,
      "properties": {
        "port": { "type": "integer", "minimum": 1, "maximum": 65535 }
      }
    },
    "credentials": {
      "type": "object",
      "required": ["username", "password"],
      "additionalProperties": false,
      "properties": {
        "username": { "type": "string", "minLength": 1 },
        "password": { "type": "string", "minLength": 8 }
      }
    }
  }
}
EOF

cat <<'EOF' > chart/templates/_helpers.tpl
{{- define "taskflow-values.fullname" -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
EOF

cat <<'EOF' > chart/templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "taskflow-values.fullname" . }}
  labels:
    app.kubernetes.io/name: {{ .Chart.Name }}
    app.kubernetes.io/instance: {{ .Release.Name }}
    entorno: {{ .Values.environment }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      app.kubernetes.io/name: {{ .Chart.Name }}
      app.kubernetes.io/instance: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app.kubernetes.io/name: {{ .Chart.Name }}
        app.kubernetes.io/instance: {{ .Release.Name }}
    spec:
      containers:
        - name: app
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
          ports:
            - name: http
              containerPort: 80
          env:
            - name: APP_ENV
              value: {{ .Values.environment | quote }}
          envFrom:
            - secretRef:
                name: {{ include "taskflow-values.fullname" . }}-creds
EOF

cat <<'EOF' > chart/templates/secret.yaml
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "taskflow-values.fullname" . }}-creds
  labels:
    app.kubernetes.io/instance: {{ .Release.Name }}
type: Opaque
stringData:
  APP_USERNAME: {{ .Values.credentials.username | quote }}
  APP_PASSWORD: {{ required "credentials.password es obligatorio (inyectalo con -f valores cifrados o --set)" .Values.credentials.password | quote }}
EOF

cat <<'EOF' > chart/templates/service.yaml
apiVersion: v1
kind: Service
metadata:
  name: {{ include "taskflow-values.fullname" . }}
  labels:
    app.kubernetes.io/instance: {{ .Release.Name }}
spec:
  type: ClusterIP
  selector:
    app.kubernetes.io/name: {{ .Chart.Name }}
    app.kubernetes.io/instance: {{ .Release.Name }}
  ports:
    - name: http
      port: {{ .Values.service.port }}
      targetPort: http
EOF

# --- Values por entorno (precedencia) ---------------------------------------
cat <<'EOF' > env/dev.yaml
environment: dev
replicaCount: 1
image:
  tag: "1.25-alpine"
EOF

cat <<'EOF' > env/prod.yaml
environment: prod
replicaCount: 3
image:
  tag: "1.27-alpine"
service:
  port: 8080
EOF

# --- Secreto cifrado (fuera del chart y del control de versiones) -----------
# Se cifra con ansible-vault para no dejar el valor en claro en el escenario.
VAULT_PW="$WORK_DIR/.vault-password-file"
if command -v openssl >/dev/null 2>&1; then
  openssl rand -hex 24 > "$VAULT_PW"
else
  head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$VAULT_PW"
fi
chmod 0600 "$VAULT_PW"

cat <<'EOF' > env/secret.yaml
# Valores sensibles. Cifrado en el lugar: nunca en claro en el repo.
credentials:
  password: "demo-app-pass-2026"
EOF

export PYTHONWARNINGS=ignore
"$VENV/bin/ansible-vault" encrypt \
  --vault-password-file "$VAULT_PW" \
  --encrypt-vault-id default \
  --output env/secret.yaml.tmp \
  env/secret.yaml
mv -- env/secret.yaml.tmp env/secret.yaml
chmod 0600 env/secret.yaml
head -1 env/secret.yaml | grep -q '^\$ANSIBLE_VAULT;' || die "el secreto no quedó cifrado"
rm -f -- env/secret.yaml.tmp

cat <<'EOF' > .gitignore
.vault-password-file
env/secret.yaml
state/*.log
EOF

cat <<EOF
=================================================================
CHART CON ESQUEMA LISTO EN: $WORK_DIR/chart
CONSIGNA (values jerárquicos, values.schema.json y secretos):
1. Verificá la validación de esquema:
   cd $WORK_DIR
   helm lint chart/                                    # OK con los defaults
   helm template demo chart/ --namespace $NS --set replicaCount=99   # DEBE fallar
2. Precedencia de values (menor a mayor):
   helm template demo chart/ --namespace $NS -f env/dev.yaml \\
     -f env/prod.yaml --set replicaCount=5 | grep -E 'replicas:|entorno:|nginx'
3. Inyectá el secreto cifrado SIN escribirlo en ningún archivo del repo:
   $VENV/bin/ansible-vault view --vault-password-file $VAULT_PW env/secret.yaml > /tmp/secret.yaml
   helm install demo chart/ --namespace $NS --create-namespace \\
     -f env/prod.yaml -f /tmp/secret.yaml
   kubectl get secret -n $NS -o jsonpath='{.items[0].data.APP_PASSWORD}' | base64 -d | wc -c
4. Verificá qué values quedaron guardados en el release:
   helm get values demo -n $NS
5. Validación completa con respuestas:
   bash soluciones/08_helm_gitops/03_lab_helm_values_schema_y_secretos.answers.sh
El lab crea SÓLO el namespace $NS. Cleanup:
HELM_CLEANUP_CONFIRM=taskflow-helm-values bash cleanup/08_helm_gitops/03_lab_helm_values_schema_y_secretos.cleanup.sh
=================================================================
EOF
