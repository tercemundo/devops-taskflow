#!/usr/bin/env bash
# ============================================================================
# CLEANUP — Lab 09: fichero de variables de Terraform y propagación a Ansible
# Módulo: 05_iac
#
# 1. Destruye con terraform destroy el contenedor tf-lab-vars que creó este
#    lab (sólo si el estado y el label lo atribuyen a este ejercicio).
# 2. Borra /tmp/lab-infra-tf-vars si conserva la marca de este lab.
# NO borra Terraform, el venv de Ansible, las colecciones instaladas, la
# imagen python:3.12-slim, el cluster k3d ni el stack de Gitea.
#
# Pide confirmación antes de destruir: pasá --yes para no consultar.
# ============================================================================
set -euo pipefail

LAB="/tmp/lab-infra-tf-vars"
EXPECTED_LAB="/tmp/lab-infra-tf-vars"
OWNER="09_lab_terraform_variables_y_propagacion_a_ansible"
CONTAINER_NAME="tf-lab-vars"
TOOLS_DIR="/home/devops/devops-taskflow-tools"
AUTO_YES=0

for arg in "$@"; do
  case "$arg" in
    --yes|-y) AUTO_YES=1 ;;
    *) echo "ERROR: argumento desconocido: $arg (sólo se admite --yes)" >&2; exit 1 ;;
  esac
done

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un directorio que sea enlace simbólico: $LAB" >&2
  exit 1
}

TF_BIN=""
for candidato in "$TOOLS_DIR/bin/terraform" "$(command -v terraform || true)" /usr/local/bin/terraform; do
  if [[ -n "$candidato" && -x "$candidato" ]] && "$candidato" version >/dev/null 2>&1; then
    TF_BIN="$candidato"
    break
  fi
done

# --- Estado: nada que limpiar ----------------------------------------------
if [[ ! -e "$LAB" ]]; then
  echo "OK: $LAB no existe; no hay recursos locales del lab que limpiar."
  if command -v docker >/dev/null 2>&1 && docker inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
    echo "AVISO: existe un contenedor llamado $CONTAINER_NAME pero sin escenario;"
    echo "       este cleanup no lo toca (puede ser de otro ejercicio)."
  fi
  echo "No se borró Terraform, el venv de Ansible ni las colecciones instaladas."
  exit 0
fi
[[ -d "$LAB" ]] || {
  echo "ERROR: $LAB no es un directorio; se preserva" >&2
  exit 1
}
[[ "$(cat "$LAB/.taskflow-lab-owner" 2>/dev/null || true)" == "$OWNER" ]] || {
  echo "ERROR: $LAB no tiene la guarda de propiedad $OWNER; se preserva" >&2
  exit 1
}

# --- 1. Destruir el contenedor con terraform -------------------------------
if [[ -f "$LAB/iac/terraform.tfstate" && -n "$TF_BIN" ]]; then
  # El nombre sale de los outputs de Terraform: es lo que el estado gestiona.
  contenedor="$("$TF_BIN" -chdir="$LAB/iac" output -raw container_name 2>/dev/null || true)"
  [[ -n "$contenedor" ]] || contenedor="$CONTAINER_NAME"
  etiqueta=""
  if command -v docker >/dev/null 2>&1 && docker inspect "$contenedor" >/dev/null 2>&1; then
    etiqueta="$(docker inspect -f '{{index .Config.Labels "lab"}}' "$contenedor" 2>/dev/null || true)"
  fi

  echo "OBJETO A DESTRUIR EN DOCKER (gestionado por Terraform)"
  echo "  nombre:   $contenedor"
  echo "  imagen:   python:3.12-slim (NO se borra)"
  echo "  label:    lab=${etiqueta:-<sin label>}"
  if command -v docker >/dev/null 2>&1 && docker inspect "$contenedor" >/dev/null 2>&1; then
    echo "  estado:   $(docker inspect -f '{{.State.Status}}' "$contenedor")"
    echo "  puertos:  $(docker inspect -f '{{range $p, $b := .NetworkSettings.Ports}}{{$p}}->{{(index $b 0).HostIp}}:{{(index $b 0).HostPort}} {{end}}' "$contenedor" 2>/dev/null || true)"
    echo "  usuario:  $(docker exec "$contenedor" bash -c 'ls /home 2>/dev/null | head -1' 2>/dev/null || echo 'n/d')"
  else
    echo "  estado:   no existe (el estado de Terraform queda para reconciliar)"
  fi
  echo "  creado:   $(docker inspect -f '{{.Created}}' "$contenedor" 2>/dev/null || echo 'n/d')"
  echo "  motivo:   es el contenedor que creó este lab y ya no se usa"
  echo

  if [[ "$etiqueta" != "$OWNER" ]]; then
    echo "ERROR: el contenedor no tiene el label $OWNER; no se destruye nada." >&2
    exit 1
  fi

  if [[ "$AUTO_YES" != "1" ]]; then
    printf 'Destruir este contenedor con terraform destroy? [escribí "si" para confirmar] '
    read -r respuesta
    [[ "$respuesta" == "si" ]] || { echo "OK: cancelado por el usuario; no se destruyó nada."; exit 0; }
  fi

  (cd "$LAB/iac" && "$TF_BIN" destroy -input=false -auto-approve -no-color -var-file=lab.tfvars) \
    || { echo "ERROR: terraform destroy falló; se preserva $LAB para inspección." >&2; exit 1; }

  if command -v docker >/dev/null 2>&1 && docker inspect "$contenedor" >/dev/null 2>&1; then
    echo "ERROR: el contenedor sigue existiendo después del destroy." >&2
    exit 1
  fi
  echo "OK: contenedor destruido con terraform destroy."
else
  echo "No hay terraform.tfstate de este lab: no hay contenedor que destruir."
fi

# --- 2. Quitar el escenario local ------------------------------------------
echo
echo "OBJETO LOCAL A ELIMINAR (exclusivo de este ejercicio)"
echo "  directorio: $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1))"
echo "  incluye: el fichero lab.tfvars, los .tf, .terraform/ del provider,"
echo "           inventory y playbook generados, clave SSH y state/ con logs"
echo

rm -rf -- "$LAB"

echo "OK: limpieza completada."
echo "NO se borró Terraform, el venv de Ansible ni las colecciones community.docker /"
echo "ansible.posix. La imagen python:3.12-slim y el cluster k3d quedan intactos."
