#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 02 (06_helm_gitops): dependencias, hooks y helm test
# Módulo: 06_helm_gitops
#
# Desinstala el release demo del namespace taskflow-helm-deps, borra el
# namespace con HELM_CLEANUP_CONFIRM=taskflow-helm-deps y elimina
# /tmp/lab-infra-helm-deps si conserva la marca de este lab.
# NO toca monitoring, kube-system, Gitea ni otros releases/namespaces.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-helm-deps"
EXPECTED_LAB="/tmp/lab-infra-helm-deps"
OWNER="02_lab_helm_dependencias_hooks_y_test"
NS="taskflow-helm-deps"
RELEASE="demo"
CONFIRM_TOKEN="taskflow-helm-deps"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] \
  || die "ruta inesperada, no se borra nada: $LAB"
[[ ! -L "$LAB" ]] || die "no se limpiará un directorio que sea enlace simbólico: $LAB"

# Sin helm/kubectl no se puede tocar el cluster, pero el escenario local SI se
# puede borrar. Se avisa y se sigue: abortar dejaria el lab a medias y sin
# publicar el token de confirmacion.
TIENE_HELM=1; TIENE_KUBECTL=1
command -v helm >/dev/null 2>&1 || { TIENE_HELM=0; echo "AVISO: falta helm; se omite la parte del cluster" >&2; }
command -v kubectl >/dev/null 2>&1 || { TIENE_KUBECTL=0; echo "AVISO: falta kubectl; se omite la parte del cluster" >&2; }

# --- 1. Desinstalar el release ---------------------------------------------
if [[ "$TIENE_HELM" == "1" ]]; then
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
    helm status "$RELEASE" -n "$NS" >/dev/null 2>&1 \
      && die "el release $RELEASE no se pudo desinstalar"
    echo "OK: release $RELEASE desinstalado."
  else
    echo "OK: el release $RELEASE no existe en $NS; nada que desinstalar."
  fi
fi

# --- 2. Borrar el namespace, sólo con token --------------------------------
if [[ "$TIENE_KUBECTL" == "1" ]]; then
  if kubectl get ns "$NS" >/dev/null 2>&1; then
    if [[ "${HELM_CLEANUP_CONFIRM:-}" != "$CONFIRM_TOKEN" ]]; then
      echo
      echo "OBJETO A ELIMINAR (namespace creado por este lab)"
      echo "  namespace: $NS"
      echo "  requiere:  HELM_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
      echo
      echo "AVISO: el namespace $NS NO se borra sin el token de confirmación."
    else
      echo
      echo "OBJETO A ELIMINAR (namespace creado por este lab)"
      echo "  namespace: $NS"
      echo "  confirmado con HELM_CLEANUP_CONFIRM=$CONFIRM_TOKEN"
      echo
      kubectl delete ns "$NS" --wait=true --timeout=180s >/dev/null 2>&1 || true
      kubectl get ns "$NS" >/dev/null 2>&1 && die "el namespace $NS no se pudo eliminar"
      echo "OK: namespace $NS eliminado."
    fi
  else
    echo "OK: el namespace $NS no existe; nada que borrar."
  fi
fi

# --- 3. Quitar el directorio local -----------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  echo
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: chart paraguas, subchart, Chart.lock y logs"
  echo
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
fi

echo "OK: limpieza completada."
echo "NO se tocó monitoring, kube-system, el stack de Gitea ni otros namespaces."
