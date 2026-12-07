#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 01 (06_helm_gitops): chart de Helm
# Módulo: 06_helm_gitops
#
# Desinstala el release demo del namespace taskflow-helm y elimina el
# namespace si lo creó este lab (marca .taskflow-lab-owner en el escenario).
# Requiere HELM_CLEANUP_CONFIRM=taskflow-helm para el borrado del namespace.
# Quita /tmp/lab-infra-helm si conserva la marca de este lab.
# NO toca monitoring, kube-system, Gitea ni ningún otro release/namespace.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-helm"
EXPECTED_LAB="/tmp/lab-infra-helm"
OWNER="01_lab_helm_chart_lint_template_install_rollback"
NS="taskflow-helm"
RELEASE="demo"
CONFIRM_TOKEN="taskflow-helm"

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

# --- 1. Desinstalar el release (no destructivo: sólo el release del lab) ----
if [[ "$TIENE_HELM" == "1" ]]; then
  if helm status "$RELEASE" -n "$NS" >/dev/null 2>&1; then
    echo "OBJETO A DESINSTALAR (release exclusivo de este ejercicio)"
    echo "  release:   $RELEASE"
    echo "  namespace: $NS"
    echo "  chart:     $(helm list -n "$NS" -o json 2>/dev/null \
      | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d[0]["chart"] if d else "?")' 2>/dev/null || echo '?')"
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
fi

# --- 2. Borrar el namespace, sólo con token de confirmación ----------------
if [[ "$TIENE_KUBECTL" == "1" ]]; then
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

# --- 3. Quitar el directorio local ------------------------------------------
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" ]] || die "$LAB no es un directorio; se preserva"
  [[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] \
    || die "$LAB no tiene la guarda de propiedad $OWNER; se preserva"
  echo
  echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
  echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
  echo "  incluye: chart, values, values-prod y logs de las corridas"
  echo
  rm -rf -- "$LAB"
else
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
fi

echo "OK: limpieza completada."
echo "NO se tocó monitoring, kube-system, el stack de Gitea ni otros namespaces."
