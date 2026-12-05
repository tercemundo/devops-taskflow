#!/usr/bin/env bash
# ============================================================================
# LAB 02 — Helm: dependencias/subcharts, hooks y helm test
# Módulo: 08_helm_gitops
#
# Genera un chart paraguas (umbrella) en /tmp/lab-infra-helm-deps que depende
# de un subchart LOCAL (no de un repo externo, para que funcione sin red):
#   . parent  → Deployment de la API + hook pre-install y test post-install
#   . child   → subchart de "base de datos" simulada (Secret + Service)
# Practica: helm dependency build/update, Chart.lock, orden de despliegue,
# hooks (pre-install/post-install/test) y `helm test`.
#
# Sólo crea el namespace taskflow-helm-deps. Cleanup con token
# HELM_CLEANUP_CONFIRM=taskflow-helm-deps.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-helm-deps"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm-deps"
OWNER="02_lab_helm_dependencias_hooks_y_test"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="taskflow-helm-deps"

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

step "Verificar toolchain (helm + kubectl + kubeconfig)"
command -v helm >/dev/null 2>&1 || die "falta helm en el PATH (export PATH=$TOOLS_DIR/bin:\$PATH)"
command -v kubectl >/dev/null 2>&1 || die "falta kubectl en el PATH"
[[ -n "${KUBECONFIG:-}" ]] || die "falta KUBECONFIG"
kubectl cluster-info >/dev/null 2>&1 || die "el cluster no responde con KUBECONFIG=$KUBECONFIG"
printf '  %s\n' "$(helm version --short 2>/dev/null)"

step "Generar el chart paraguas en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/parent/{charts,templates,templates/tests} "$WORK_DIR"/child/templates "$WORK_DIR"/state
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Subchart local: charts/db (se referencia por file:// en Chart.yaml) -----
mkdir -p parent/charts/db/templates
cat <<'EOF' > parent/charts/db/Chart.yaml
apiVersion: v2
name: db
description: Subchart local que simula la base de datos de TaskFlow
type: application
version: 0.1.0
appVersion: "16.1"
EOF

cat <<'EOF' > parent/charts/db/values.yaml
# Cada subchart tiene SU PROPIO values.yaml, independiente del padre.
dbName: taskflow
# El valor se inyecta desde el padre: NUNCA un secreto real en el repo.
dbPassword: "placeholder-cambiame"
EOF

cat <<'EOF' > parent/charts/db/templates/_helpers.tpl
{{- define "db.fullname" -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
EOF

cat <<'EOF' > parent/charts/db/templates/secret.yaml
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "db.fullname" . }}
  labels:
    app.kubernetes.io/name: {{ .Chart.Name }}
    app.kubernetes.io/instance: {{ .Release.Name }}
type: Opaque
stringData:
  POSTGRES_DB: {{ .Values.dbName | quote }}
  POSTGRES_PASSWORD: {{ .Values.dbPassword | quote }}
EOF

cat <<'EOF' > parent/charts/db/templates/service.yaml
apiVersion: v1
kind: Service
metadata:
  name: {{ include "db.fullname" . }}
  labels:
    app.kubernetes.io/name: {{ .Chart.Name }}
    app.kubernetes.io/instance: {{ .Release.Name }}
spec:
  type: ClusterIP
  selector:
    app.kubernetes.io/name: {{ .Chart.Name }}
    app.kubernetes.io/instance: {{ .Release.Name }}
  ports:
    - name: postgres
      port: 5432
      targetPort: 5432
EOF

# --- Chart padre ------------------------------------------------------------
cat <<'EOF' > parent/Chart.yaml
apiVersion: v2
name: taskflow-umbrella
description: Chart paraguas con subchart local, hooks y tests
type: application
version: 0.1.0
appVersion: "1.0.0"
dependencies:
  # Dependencia LOCAL por ruta: no necesita repositorio ni red.
  - name: db
    version: 0.1.0
    repository: "file://charts/db"
EOF

cat <<'EOF' > parent/values.yaml
api:
  replicaCount: 1
  image:
    repository: nginx
    tag: "1.25-alpine"

# Valores que se propagan al subchart. La clave es el NOMBRE del subchart.
db:
  dbName: taskflow
  # Placeholder de demostración; se sobreescribe en tiempo de instalación.
  dbPassword: "placeholder-cambiame"
EOF

cat <<'EOF' > parent/templates/_helpers.tpl
{{- define "taskflow-umbrella.fullname" -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
EOF

cat <<'EOF' > parent/templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "taskflow-umbrella.fullname" . }}-api
  labels:
    app.kubernetes.io/name: taskflow-api
    app.kubernetes.io/instance: {{ .Release.Name }}
spec:
  replicas: {{ .Values.api.replicaCount }}
  selector:
    matchLabels:
      app.kubernetes.io/name: taskflow-api
      app.kubernetes.io/instance: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app.kubernetes.io/name: taskflow-api
        app.kubernetes.io/instance: {{ .Release.Name }}
    spec:
      containers:
        - name: api
          image: "{{ .Values.api.image.repository }}:{{ .Values.api.image.tag }}"
          ports:
            - name: http
              containerPort: 80
          env:
            - name: DB_HOST
              # `.Values.db` viene del subchart; `db.fullname` es un helper SUYO.
              value: {{ .Release.Name }}-db
            - name: DB_NAME
              value: {{ .Values.db.dbName | quote }}
EOF

# Hook pre-install: crea un ConfigMap "marcador" antes que cualquier recurso.
cat <<'EOF' > parent/templates/hook-pre-install.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "taskflow-umbrella.fullname" . }}-preinstall
  annotations:
    # Los hooks NO forman parte del release: tienen anotación y peso propio.
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation
data:
  mensaje: "migraciones previas ejecutadas"
EOF

# Hook post-install: se ejecuta DESPUÉS de que todos los recursos estén creados.
cat <<'EOF' > parent/templates/hook-post-install.yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ include "taskflow-umbrella.fullname" . }}-postinstall
  annotations:
    "helm.sh/hook": post-install,post-upgrade
    "helm.sh/hook-weight": "5"
    "helm.sh/hook-delete-policy": before-hook-creation
spec:
  backoffLimit: 1
  template:
    spec:
      restartPolicy: Never
      containers:
        - name: smoke
          image: busybox:1.36
          command:
            - sh
            - -c
            - 'echo "post-install OK"; test -n "{{ .Values.db.dbName }}"'
EOF

# Test: sólo se ejecuta con `helm test`. Verifica que el Service del SUBCHART
# resuelve por DNS dentro del cluster (sin depender de que haya endpoints
# reales, porque la base de datos del lab es simulada).
cat <<'EOF' > parent/templates/tests/test-connection.yaml
apiVersion: v1
kind: Pod
metadata:
  name: {{ include "taskflow-umbrella.fullname" . }}-test-connection
  annotations:
    "helm.sh/hook": test
    "helm.sh/hook-delete-policy": before-hook-creation
spec:
  restartPolicy: Never
  containers:
    - name: dns-check
      image: busybox:1.36
      command: ['sh', '-c']
      args:
        - |
          set -e
          FQDN="{{ .Release.Name }}-db.{{ .Release.Namespace }}.svc.cluster.local"
          echo "Comprobando el Service del subchart: $FQDN"
          nslookup "$FQDN" | grep -E '^Address: [0-9]' >/dev/null
          echo "Comprobando la DB configurada: {{ .Values.db.dbName }}"
          test -n "{{ .Values.db.dbName }}"
          echo "OK: subchart y valores propagados correctamente"
EOF

cat <<'EOF' > .gitignore
state/*.log
*.tgz
charts/*/  !charts/db/
EOF

cat <<EOF
=================================================================
CHART PARAGUAS LISTO EN: $WORK_DIR/parent
CONSIGNA (dependencias, hooks y test):
1. Construí las dependencias y mirá el lock:
   cd $WORK_DIR
   helm dependency list parent/
   helm dependency build parent/      # o: helm dependency update parent/
   ls parent/charts/ && cat parent/Chart.lock
2. Inspeccioná el orden y los hooks:
   helm template demo parent/ --namespace $NS | grep -E '^# Source|^kind:'
   helm template demo parent/ --namespace $NS | grep -B2 'helm.sh/hook'
3. Instalá y observá que los hooks corren solos:
   helm install demo parent/ --namespace $NS --create-namespace
   kubectl get cm,job -n $NS
4. Corré el test del chart:
   helm test demo -n $NS
5. Validación completa con respuestas:
   bash soluciones/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.answers.sh
El lab crea SÓLO el namespace $NS. Cleanup:
HELM_CLEANUP_CONFIRM=taskflow-helm-deps bash cleanup/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.cleanup.sh
=================================================================
EOF
