#!/usr/bin/env bash
# ============================================================================
# LAB 05 — Empaquetar TaskFlow en un chart Helm y entregarlo por GitOps
# Módulo: 10_app_integrador
#
# Genera en /tmp/lab-app-helm-gitops:
#   . chart/taskflow/: Chart.yaml, values.yaml, values-prod.yaml y plantillas
#     (namespace, configmap, secret-ref, mariadb statefulset, deployments,
#      services, ingress y helpers).
#   . argocd/application.yaml: Application de ArgoCD que apunta a Git.
#   . gitops-repo/: manifiestos renderizados (helm template) listos para
#     commitear al repo de GitOps.
#
# NO instala nada ni contacta ArgoCD/Gitea: eso lo hace la answers.
# Requiere helm + ArgoCD (módulo 08) para el modo live.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-app-helm-gitops"
EXPECTED_WORK_DIR="/tmp/lab-app-helm-gitops"
OWNER="05_lab_helm_gitops"
REPO="/home/devops/devops-taskflow"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
NS="taskflow-app"
APP_NAME="taskflow"
ARGOCD_NS="taskflow-argocd"
GITEA_REPO="taskflow-gitops-10"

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

step "Verificar helm y kubectl"
for bin in helm kubectl; do
  command -v "$bin" >/dev/null 2>&1 || export PATH="$TOOLS_DIR/bin:$PATH"
  command -v "$bin" >/dev/null 2>&1 || die "falta $bin"
done
export KUBECONFIG="${KUBECONFIG:-$TOOLS_DIR/kubeconfig}"
echo "  helm: $(helm version --short 2>/dev/null)"

step "Generar el escenario en $WORK_DIR"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{chart/taskflow/templates,argocd,gitops-repo}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
CH="$WORK_DIR/chart/taskflow"

# ---------------------------------------------------------------------------
step "Chart.yaml"
cat <<'EOS' > "$CH/Chart.yaml"
apiVersion: v2
name: taskflow
description: Stack TaskFlow (backend, audit-worker, frontend, MariaDB)
type: application
version: 0.1.0
appVersion: "1.0.0"
EOS

step "values.yaml (valores por defecto de desarrollo)"
cat <<'EOS' > "$CH/values.yaml"
# Valores por defecto. Se sobreescriben con values-<entorno>.yaml.
# La MISMA plantilla sirve para dev y prod: sólo cambian los valores.

namespace: taskflow-app

# Repositorio de imágenes. El tag por defecto es el SHA; en GitOps, ArgoCD
# renderiza con el tag que esté fijado en el values del entorno.
image:
  registry: taskflow-cicd-registry:5000
  tag: "1.0.0"
  pullPolicy: IfNotPresent

backend:
  replicas: 2
  resources:
    requests: {cpu: 100m, memory: 128Mi}
    limits: {cpu: 300m, memory: 256Mi}

audit:
  replicas: 1
  resources:
    requests: {cpu: 50m, memory: 64Mi}
    limits: {cpu: 200m, memory: 128Mi}

frontend:
  replicas: 1
  resources:
    requests: {cpu: 50m, memory: 64Mi}
    limits: {cpu: 200m, memory: 128Mi}

mariadb:
  image: mariadb:11.4
  storage: 1Gi
  storageClass: local-path
  resources:
    requests: {cpu: 100m, memory: 256Mi}
    limits: {cpu: 500m, memory: 512Mi}

# Nombres de las claves del Secret de credenciales. El Secret se crea aparte
# (no se versiona); el chart sólo lo referencia.
dbSecret: db-credentials

ingress:
  enabled: true
  className: traefik
  host: taskflow.local
EOS

step "values-prod.yaml (sólo lo que cambia)"
cat <<'EOS' > "$CH/values-prod.yaml"
# Overlay de producción: la plantilla es la misma; cambian réplicas y recursos.
backend:
  replicas: 3
  resources:
    requests: {cpu: 200m, memory: 256Mi}
    limits: {cpu: 500m, memory: 512Mi}

audit:
  replicas: 2

mariadb:
  storage: 5Gi
EOS

step "Plantillas del chart"
cat <<'EOS' > "$CH/templates/_helpers.tpl"
{{- define "taskflow.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "taskflow.labels" -}}
app.kubernetes.io/name: {{ include "taskflow.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}
EOS

cat <<'EOS' > "$CH/templates/namespace.yaml"
{{- /*
El namespace NO se declara en el chart: Helm instala el release DENTRO de un
namespace que debe existir (`helm install -n <ns> --create-namespace` lo crea).
Si el chart declarara su propio Namespace, Helm intentaría poseer el namespace
donde él mismo vive y fallaría con:
  "invalid ownership metadata ... must be set to Helm"
Esta plantilla queda vacía a propósito para documentar esa decisión.
*/ -}}
EOS

cat <<'EOS' > "$CH/templates/configmap.yaml"
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
data:
  AUDIT_URL: "http://audit-worker:8001"
  DB_HOST: "mariadb"
  DB_NAME: "taskflow"
EOS

cat <<'EOS' > "$CH/templates/mariadb.yaml"
apiVersion: v1
kind: Service
metadata:
  name: mariadb
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  clusterIP: None
  selector:
    app: mariadb
  ports:
    - name: mysql
      port: 3306
      targetPort: 3306
---
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: mariadb
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  serviceName: mariadb
  replicas: 1
  selector:
    matchLabels:
      app: mariadb
  template:
    metadata:
      labels:
        app: mariadb
    spec:
      securityContext:
        fsGroup: 999
      containers:
        - name: mariadb
          image: {{ .Values.mariadb.image }}
          ports:
            - name: mysql
              containerPort: 3306
          envFrom:
            - secretRef:
                name: {{ .Values.dbSecret }}
          volumeMounts:
            - name: data
              mountPath: /var/lib/mysql
          readinessProbe:
            exec:
              command: ["healthcheck.sh", "--connect", "--innodb_initialized"]
            initialDelaySeconds: 10
            periodSeconds: 5
            failureThreshold: 6
          resources:
            {{- toYaml .Values.mariadb.resources | nindent 12 }}
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        storageClassName: {{ .Values.mariadb.storageClass }}
        resources:
          requests:
            storage: {{ .Values.mariadb.storage }}
EOS

cat <<'EOS' > "$CH/templates/backend.yaml"
apiVersion: v1
kind: Service
metadata:
  name: backend-api
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  selector:
    app: backend-api
  ports:
    - name: http
      port: 8000
      targetPort: 8000
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: backend-api
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  replicas: {{ .Values.backend.replicas }}
  selector:
    matchLabels:
      app: backend-api
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  template:
    metadata:
      labels:
        app: backend-api
    spec:
      containers:
        - name: backend-api
          image: "{{ .Values.image.registry }}/taskflow-api:{{ .Values.image.tag }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - name: http
              containerPort: 8000
          envFrom:
            - configMapRef:
                name: app-config
          env:
            - name: DB_USER
              valueFrom:
                secretKeyRef: {name: {{ .Values.dbSecret }}, key: MARIADB_USER}
            - name: DB_PASS
              valueFrom:
                secretKeyRef: {name: {{ .Values.dbSecret }}, key: MARIADB_PASSWORD}
          readinessProbe:
            httpGet: {path: /health/ready, port: http}
            initialDelaySeconds: 5
            periodSeconds: 5
          livenessProbe:
            httpGet: {path: /health/live, port: http}
            initialDelaySeconds: 20
            periodSeconds: 10
          resources:
            {{- toYaml .Values.backend.resources | nindent 12 }}
EOS

cat <<'EOS' > "$CH/templates/audit.yaml"
apiVersion: v1
kind: Service
metadata:
  name: audit-worker
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  selector:
    app: audit-worker
  ports:
    - name: http
      port: 8001
      targetPort: 8001
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: audit-worker
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  replicas: {{ .Values.audit.replicas }}
  selector:
    matchLabels:
      app: audit-worker
  template:
    metadata:
      labels:
        app: audit-worker
    spec:
      containers:
        - name: audit-worker
          image: "{{ .Values.image.registry }}/taskflow-audit:{{ .Values.image.tag }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - name: http
              containerPort: 8001
          readinessProbe:
            httpGet: {path: /health/live, port: http}
            initialDelaySeconds: 3
            periodSeconds: 5
          livenessProbe:
            httpGet: {path: /health/live, port: http}
            initialDelaySeconds: 15
            periodSeconds: 10
          resources:
            {{- toYaml .Values.audit.resources | nindent 12 }}
EOS

cat <<'EOS' > "$CH/templates/frontend.yaml"
apiVersion: v1
kind: Service
metadata:
  name: frontend
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  selector:
    app: frontend
  ports:
    - name: http
      port: 8080
      targetPort: 8080
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  replicas: {{ .Values.frontend.replicas }}
  selector:
    matchLabels:
      app: frontend
  template:
    metadata:
      labels:
        app: frontend
    spec:
      containers:
        - name: frontend
          image: "{{ .Values.image.registry }}/taskflow-web:{{ .Values.image.tag }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - name: http
              containerPort: 8080
          readinessProbe:
            httpGet: {path: /, port: http}
            initialDelaySeconds: 3
            periodSeconds: 5
          livenessProbe:
            httpGet: {path: /, port: http}
            initialDelaySeconds: 15
            periodSeconds: 10
          resources:
            {{- toYaml .Values.frontend.resources | nindent 12 }}
EOS

cat <<'EOS' > "$CH/templates/ingress.yaml"
{{- if .Values.ingress.enabled }}
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: taskflow
  namespace: {{ .Values.namespace }}
  labels:
    {{- include "taskflow.labels" . | nindent 4 }}
spec:
  ingressClassName: {{ .Values.ingress.className }}
  rules:
    - host: {{ .Values.ingress.host }}
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: frontend
                port: {number: 8080}
{{- end }}
EOS

step "Application de ArgoCD (GitOps declarativo)"
cat <<'EOS' > "$WORK_DIR/argocd/application.yaml"
# ArgoCD vigila este repo y reconcilia el clúster con lo que hay en Git.
# El clúster NO se cambia a mano: se cambia en Git y ArgoCD aplica.
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: taskflow
  namespace: taskflow-argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  source:
    # repoURL se reemplaza por el del repo de GitOps en Gitea.
    repoURL: http://172.22.0.6:3000/taskflow/REPO_PLACEHOLDER
    targetRevision: main
    path: manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: taskflow-app
  syncPolicy:
    automated:
      prune: true      # borra lo que ya no está en Git
      selfHeal: true   # revierte cambios hechos a mano en el clúster
    syncOptions:
      - CreateNamespace=true
      - PruneLast=true
    retry:
      limit: 5
      backoff:
        duration: 5s
        factor: 2
        maxDuration: 1m
EOS

step "Renderizar el chart a manifiestos estáticos (para el repo de GitOps)"
# ArgoCD puede renderizar Helm, pero en este lab entregamos manifiestos YA
# renderizados: así el repo de GitOps es la fuente de verdad plana y se ve el
# drift con claridad.
helm template "$APP_NAME" "$CH" --namespace "$NS" > "$WORK_DIR/gitops-repo/manifests.yaml"
echo "  manifests.yaml: $(grep -c '^kind:' "$WORK_DIR/gitops-repo/manifests.yaml") objetos"

step "Validar el chart con helm lint"
if helm lint "$CH" >/dev/null 2>&1; then
  echo "  helm lint: OK"
else
  helm lint "$CH" 2>&1 | sed 's/^/  /'
fi

cat <<EOF

=================================================================
LAB 05 (HELM + GITOPS) LISTO EN: $WORK_DIR
Chart:      $CH
Overlay:    values-prod.yaml
GitOps:     $WORK_DIR/gitops-repo/manifests.yaml (renderizado)
ArgoCD:     $WORK_DIR/argocd/application.yaml

CONSIGNA:
1. Probar el chart localmente:
   helm lint $CH
   helm template taskflow $CH --namespace $NS | less
   # comparar dev vs prod:
   diff <(helm template t $CH -f $CH/values.yaml) \\
        <(helm template t $CH -f $CH/values.yaml -f $CH/values-prod.yaml)

2. Instalar el chart (sustituye los manifiestos del lab 03):
   helm upgrade --install taskflow $CH -n $NS --create-namespace \\
     --set image.tag=\$(git -C $REPO rev-parse --short HEAD)

3. Modo GitOps (live): publicar en Gitea, crear el Secret de repo y la
   Application, y ver sync/drift/self-heal:
   GITOPS_LIVE=1 bash $REPO/soluciones/10_app_integrador/05_lab_helm_gitops.answers.sh

4. Validación completa:
   bash $REPO/soluciones/10_app_integrador/05_lab_helm_gitops.answers.sh

Cleanup:
   APP_CLEANUP_CONFIRM=$WORK_DIR \\
     bash $REPO/cleanup/10_app_integrador/05_lab_helm_gitops.cleanup.sh
=================================================================
EOF
