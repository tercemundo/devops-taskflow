#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 11: Pipeline IaC k8s nginx en Gitea Actions
# Módulo: 05_iac
#
# 1. Borra el escenario local /tmp/lab-infra-tf-k8s-nginx (si tiene la marca).
# 2. Opcionalmente borra el repo remoto en Gitea (opt-in con --yes).
# 3. Barrido final en k8s por label lab=11_... (siempre, para asegurar limpieza).
# NO borra Terraform, el venv de Ansible, las colecciones, imágenes,
# el cluster k3d ni el stack de Gitea.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-tf-k8s-nginx"
EXPECTED_LAB="/tmp/lab-infra-tf-k8s-nginx"
OWNER="11_lab_iac_gitea_actions_k8s_nginx"
REPO_NAME="iac-k8s-nginx"
ENV_FILE="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
DELETE_GITEA_REPO=0

for arg in "$@"; do
  case "$arg" in
    --yes|-y) DELETE_GITEA_REPO=1 ;;
    *) echo "ERROR: argumento desconocido: $arg (usa --yes para borrar también el repo Gitea)" >&2; exit 1 ;;
  esac
done

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || { echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1; }
[[ ! -L "$LAB" ]] || { echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2; exit 1; }

# --- 1. Limpiar escenario local --------------------------------------------
LAB_EXISTS=0
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" && -O "$LAB" ]] || { echo "ERROR: ruta local insegura o ajena; se preserva $LAB" >&2; exit 1; }
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] || { echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se preserva" >&2; exit 1; }
  LAB_EXISTS=1
fi

if [[ "$LAB_EXISTS" == "1" ]]; then
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: lab.tfvars, *.tf, .terraform/, ansible/, bin/, .gitea/workflows/, files/, state/"
  rm -rf -- "$LAB"
  echo "OK: escenario local borrado."
else
  echo "OK: $LAB no existe; no hay escenario local que limpiar."
fi

# --- 2. Barrido final en k8s (siempre, por si el pipeline no corrió) -------
export PATH="/home/devops/devops-taskflow-tools/bin:$PATH"
if kubectl cluster-info >/dev/null 2>&1; then
  echo "Barrido final en k8s (resources con label lab=$OWNER)..."
  kubectl delete deployment,service,configmap,namespace -l lab="$OWNER" --all-namespaces --ignore-not-found=true 2>/dev/null || true
  echo "OK: barrido k8s completado."
else
  echo "AVISO: clúster k3d no accesible; no se hizo barrido k8s."
fi

# --- 3. Borrar repo remoto (solo opt-in) ------------------------------------
if [[ "$DELETE_GITEA_REPO" == "1" ]]; then
  [[ -f "$ENV_FILE" && -r "$ENV_FILE" ]] || { echo "ERROR: falta $ENV_FILE para borrar repo remoto" >&2; exit 1; }
  set -a; source "$ENV_FILE"; set +a
  [[ -n "${GITEA_TOKEN:-}" ]] || { echo "ERROR: falta GITEA_TOKEN en $ENV_FILE" >&2; exit 1; }
  API="${GITEA_LOCAL_URL%/}/api/v1"
  AUTH="Authorization: token ${GITEA_TOKEN}"
  echo "Borrando repo remoto $GITEA_REPO_OWNER/$REPO_NAME ..."
  code=$(curl -sS -o /dev/null -w '%{http_code}' -X DELETE -H "$AUTH" "$API/repos/$GITEA_REPO_OWNER/$REPO_NAME")
  [[ "$code" == "204" || "$code" == "404" ]] || { echo "ERROR: no se pudo borrar el repo (HTTP $code)" >&2; exit 1; }
  [[ "$code" == "204" ]] && echo "OK: repo remoto borrado (HTTP 204)." || echo "OK: repo remoto ya no existía (HTTP 404)."
else
  echo "Repo remoto $REPO_NAME conservado (usa --yes para borrarlo)."
fi

echo
echo "NO se borró Terraform, el venv de Ansible ni las colecciones kubernetes.core / community.kubernetes."
echo "La imagen nginx:alpine, el cluster k3d y el stack de Gitea quedan intactos."