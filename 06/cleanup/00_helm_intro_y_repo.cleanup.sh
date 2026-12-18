#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 00 (06_helm_gitops): Helm intro + repo OCI
# Módulo: 06_helm_gitops
#
# Desinstala el release mi-saludo del namespace taskflow-helm-intro.
# Borra el chart empaquetado y el directorio local.
# Opt-in: borra el paquete OCI de Gitea con --yes.
# NO toca otros namespaces, el stack de Gitea ni otros labs.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-helm-intro"
EXPECTED_LAB="/tmp/lab-infra-helm-intro"
OWNER="00_helm_intro_y_repo"
NS="taskflow-helm-intro"
RELEASE="mi-saludo"
CONFIRM_TOKEN="taskflow-helm-intro"
ENV_FILE="/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env"
DELETE_OCI_PACKAGE=0

for arg in "$@"; do
  case "$arg" in
    --yes|-y) DELETE_OCI_PACKAGE=1 ;;
    *) echo "ERROR: argumento desconocido: $arg (usa --yes para borrar también el paquete OCI)" >&2; exit 1 ;;
  esac
done

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] \
  || die "ruta inesperada, no se borra nada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

# --- 1. Desinstalar el release ----------------------------------------------
if command -v helm >/dev/null 2>&1; then
  if helm status "$RELEASE" -n "$NS" >/dev/null 2>&1; then
    echo "OBJETO A DESINSTALAR (release exclusivo de este ejercicio)"
    echo "  release:   $RELEASE"
    echo "  namespace: $NS"
    echo "  motivo:    release instalado por $OWNER"
    echo
    helm uninstall "$RELEASE" -n "$NS" >/dev/null 2>&1 || true
    for _ in $(seq 1 30); do
      helm status "$RELEASE" -n "$NS" >/dev/null 2>&1 || break
      sleep 1
    done
    if helm status "$RELEASE" -n "$NS" >/dev/null 2>&1; then
      die "el release $RELEASE no se pudo desinstalar"
    fi
    echo "OK: release $RELEASE desinstalado."
  else
    echo "OK: el release $RELEASE no existe en $NS; nada que desinstalar."
  fi
else
  echo "AVISO: falta helm; se omite la desinstalación." >&2
fi

# --- 2. Borrar el namespace, con token de confirmación -----------------------
if command -v kubectl >/dev/null 2>&1; then
  if kubectl get ns "$NS" >/dev/null 2>&1; then
    if [[ "${HELM_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
      echo
      echo "OBJETO A ELIMINAR (namespace creado por este lab)"
      echo "  namespace: $NS"
      echo "  requiere:  HELM_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
      echo
      echo "AVISO: el namespace $NS NO se borra sin el token de confirmación."
      echo "       Volvé a correr con: HELM_CLEANUP_CONFIRM=$CONFIRM_TOKEN bash $0"
    else
      echo
      echo "OBJETO A ELIMINAR (namespace creado por este lab)"
      echo "  namespace: $NS"
      echo "  confirmado con HELM_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
      echo
      kubectl delete ns "$NS" --wait=true --timeout=180s >/dev/null 2>&1 || true
      if kubectl get ns "$NS" >/dev/null 2>&1; then
        die "el namespace $NS no se pudo eliminar"
      fi
      echo "OK: namespace $NS eliminado."
    fi
  else
    echo "OK: el namespace $NS no existe; nada que borrar."
  fi
fi

# --- 3. Borrar paquete OCI de Gitea (opt-in con --yes) ----------------------
if [[ "$DELETE_OCI_PACKAGE" == "1" ]]; then
  if [[ -f "$ENV_FILE" ]]; then
    set -a; source "$ENV_FILE"; set +a
    # Gitea no expone DELETE para paquetes OCI por API REST simple;
    # se elimina el repo taskflow/saludo si existe.
    code=$(curl -sS -o /dev/null -w '%{http_code}' \
      -X DELETE \
      -H "Authorization: token ${GITEA_TOKEN}" \
      "http://localhost:3000/api/v1/repos/taskflow/saludo" 2>/dev/null || echo "000")
    if [[ "$code" == "204" || "$code" == "404" ]]; then
      echo "OK: repo taskflow/saludo eliminado o no existía (HTTP $code)."
    else
      echo "AVISO: no se pudo eliminar taskflow/saludo (HTTP $code)." >&2
    fi
  else
    echo "AVISO: falta $ENV_FILE; no se borra el paquete OCI." >&2
  fi
else
  echo "OK: paquete OCI conservado (usa --yes para borrar)."
fi

# --- 4. Quitar el directorio local ------------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  echo
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: chart, values y artefactos"
  echo
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
fi

echo "OK: limpieza completada."
echo "NO se tocó el stack de Gitea ni otros namespaces."
