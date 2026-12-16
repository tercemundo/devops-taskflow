#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 10: Pipeline de IaC en Gitea Actions
# Módulo: 05_iac
#
# 1. Borra el escenario local /tmp/lab-infra-tf-gitea-actions (si tiene la marca).
# 2. Opcionalmente borra el repo remoto en Gitea (opt-in con DELETE_GITEA_REPO).
# NO borra Terraform, el venv de Ansible, las colecciones, la imagen
# python:3.12-slim, el cluster k3d ni el stack de Gitea.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-tf-gitea-actions"
EXPECTED_LAB="/tmp/lab-infra-tf-gitea-actions"
OWNER="10_lab_iac_gitea_actions_pipeline"
REPO_NAME="iac-pipeline"
ENV_FILE="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
DELETE_GITEA_REPO="${DELETE_GITEA_REPO:-}"
GITEA_TOKEN=""

for arg in "$@"; do
  case "$arg" in
    --yes|-y) DELETE_GITEA_REPO="iac-pipeline" ;;
    *) echo "ERROR: argumento desconocido: $arg (usa --yes para borrar también el repo Gitea)" >&2; exit 1 ;;
  esac
done

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2; exit 1
}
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
  echo "  incluye: lab.tfvars, *.tf, .terraform/, ansible/, bin/, .gitea/workflows/, keys/, state/"
  rm -rf -- "$LAB"
  echo "OK: escenario local borrado."
else
  echo "OK: $LAB no existe; no hay escenario local que limpiar."
fi

# --- 2. Borrar repo remoto (solo opt-in) ------------------------------------
if [[ -n "$DELETE_GITEA_REPO" && "$DELETE_GITEA_REPO" == "$REPO_NAME" ]]; then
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
echo "NO se borró Terraform, el venv de Ansible ni las colecciones community.docker / ansible.posix."
echo "La imagen python:3.12-slim, el cluster k3d y el stack de Gitea quedan intactos."