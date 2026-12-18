#!/usr/bin/env bash
# ============================================================================
# LAB 00 — Helm: intro, parametrización básica y repo OCI en Gitea
# Módulo: 06_helm_gitops
#
# Genera un chart mínimo en /tmp/lab-infra-helm-intro con errores típicos
# a corregir, y prepara el escenario para publicar el chart en el registry
# OCI de Gitea. NO toca el cluster, el stack de Gitea ni otros labs.
#
# Requiere: helm en el PATH. NO instala helm ni toca el cluster.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-helm-intro"
EXPECTED_WORK_DIR="/tmp/lab-infra-helm-intro"
OWNER="00_helm_intro_y_repo"
TOOLS_DIR="/home/devops/devops-taskflow-tools"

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
step "Verificar toolchain (helm)"
command -v helm >/dev/null 2>&1 || die "falta helm en el PATH (export PATH=$TOOLS_DIR/bin:\$PATH)"
printf '  %s\n' "$(helm version --short 2>/dev/null)"

# --- Escenario --------------------------------------------------------------
step "Generar el chart en $WORK_DIR/chart"
umask 027
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/chart/templates "$WORK_DIR"/state
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- Chart.yaml (con un error intencional: falta type) ----------------------
cat <<'EOF' > chart/Chart.yaml
apiVersion: v2
name: saludo
description: Chart minimal de demostración — intro a Helm
# ERROR INTENCIONAL: falta "type: application" (el lab lo corrige)
version: 0.1.0
appVersion: "1.0.0"
EOF

# --- values.yaml ------------------------------------------------------------
cat <<'EOF' > chart/values.yaml
# Valores por defecto del chart.
# Se sobreescriben con --set o -f valores-extra.yaml
mensaje: "hola desde helm"
replicas: 1
namespace: default
EOF

# --- Plantilla con errores típicos ------------------------------------------
cat <<'EOF' > chart/templates/configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ .Release.Name }}-saludo
  namespace: {{ .Values.namespace }}
data:
  replicas: {{ .Values.replicas | quote }}
  mensaje: {{ .Values.mensaje | quote }}
EOF

# --- values-extra.yaml (para practicar --set y -f) --------------------------
cat <<'EOF' > chart/values-extra.yaml
# Override de values para practicar la precedencia:
#   defaults < -f archivo < --set
mensaje: "hola desde helm con override"
replicas: 3
EOF

# --- README -----------------------------------------------------------------
cat <<'EOF' > chart/README.md
# saludo

Chart mínimo de demostración para el lab 00 de Helm.

## Uso

```bash
# Instalar con defaults
helm install mi-saludo ./chart

# Instalar con override
helm install mi-saludo ./chart -f chart/values-extra.yaml

# Instalar con --set (máxima prioridad)
helm install mi-saludo ./chart --set mensaje="desde --set" --set replicas=5

# Publicar en OCI (Gitea)
helm package ./chart
helm push saludo-0.1.0.tgz oci://localhost:3000/taskflow --plain-http
```
EOF

# --- state/ -----------------------------------------------------------------
cat <<'EOF' > state/README.md
# Estado del lab

Este directorio almacena artefactos generados durante el ejercicio
(paquetes .tgz, logs, etc.).
EOF

# --- .gitignore -------------------------------------------------------------
cat <<'EOF' > chart/.gitignore
*.tgz
EOF

# --- Verificación -----------------------------------------------------------
step "Estructura generada"
find "$WORK_DIR" -type f | sort | sed "s|$WORK_DIR/|  |"

step "Resumen"
echo "  Lab 00: Helm intro + repo OCI en Gitea"
echo "  Escenario: $WORK_DIR"
echo "  Chart: $WORK_DIR/chart"
echo "  Registry OCI: oci://localhost:3000/taskflow"
echo ""
echo "Pasos:"
echo "  1. Corregir el Chart.yaml (agregar type: application)"
echo "  2. helm lint ./chart"
echo "  3. helm template ./chart  (revisar renderizado)"
echo "  4. helm install mi-saludo ./chart --namespace taskflow-helm-intro --create-namespace"
echo "  5. helm package ./chart"
echo "  6. helm push saludo-0.1.0.tgz oci://localhost:3000/taskflow --plain-http"
echo "  7. helm pull oci://localhost:3000/taskflow/saludo --plain-http --version 0.1.0"
echo ""
echo "  Respuesta: bash 06/soluciones/00_helm_intro_y_repo.answers.sh"
echo "  Cleanup:   bash 06/cleanup/00_helm_intro_y_repo.cleanup.sh"
echo "============================================================"
