#!/usr/bin/env bash
# ============================================================================
# CLEANUP — CI/CD 05: Gitea API + gt
# Por defecto borra SÓLO /tmp/lab-cicd-ghcli con marca de propiedad.
# La única mutación remota posible es borrar OWNER/taskflow-cicd-05, con cuatro
# opt-ins y verificación del ownership registrado. Nunca toca otros objetos.
# ============================================================================
set -euo pipefail
set +x

LAB="/tmp/lab-cicd-ghcli"
EXPECTED_LAB="/tmp/lab-cicd-ghcli"
MARKER_NAME=".taskflow-lab-owner"
MARKER_VALUE="taskflow-lab05-gitea-api-v1"
MANIFEST="$LAB/state/live-manifest.tsv"
ENV_FILE="${GITEA_ENV_FILE:-/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env}"
REPO_NAME="taskflow-cicd-05"
RUN_GITEA_LIVE="${RUN_GITEA_LIVE:-0}"
ALLOW_GITEA_MUTATIONS="${ALLOW_GITEA_MUTATIONS:-0}"
DELETE_GITEA_REPOSITORY="${DELETE_GITEA_REPOSITORY:-}"
KEEP_LOCAL="${KEEP_LOCAL:-0}"
CLEANUP_FAILED=0

[[ "$LAB" == "$EXPECTED_LAB" && "$LAB" != "/" ]] || {
  echo "ERROR: ruta inesperada; no se borra nada: $LAB" >&2
  exit 1
}
[[ ! -L "$LAB" ]] || {
  echo "ERROR: no se limpiará un WORK_DIR que sea enlace simbólico: $LAB" >&2
  exit 1
}
for value in "$RUN_GITEA_LIVE" "$ALLOW_GITEA_MUTATIONS" "$KEEP_LOCAL"; do
  [[ "$value" =~ ^[01]$ ]] || {
    echo "ERROR: RUN_GITEA_LIVE, ALLOW_GITEA_MUTATIONS y KEEP_LOCAL sólo admiten 0 o 1" >&2
    exit 1
  }
done
[[ -z "$DELETE_GITEA_REPOSITORY" || "$DELETE_GITEA_REPOSITORY" == "$REPO_NAME" ]] || {
  echo "ERROR: DELETE_GITEA_REPOSITORY sólo admite el objeto exacto taskflow-cicd-05" >&2
  exit 1
}
REMOTE_REQUESTED=0
[[ -n "$DELETE_GITEA_REPOSITORY" ]] && REMOTE_REQUESTED=1
if (( REMOTE_REQUESTED )); then
  [[ "$RUN_GITEA_LIVE" == "1" && "$ALLOW_GITEA_MUTATIONS" == "1" \
    && "${CONFIRM_GITEA_REPOSITORY:-}" == "$REPO_NAME" ]] || {
    echo "ERROR: borrar el repo exige RUN_GITEA_LIVE=1, ALLOW_GITEA_MUTATIONS=1," >&2
    echo "       DELETE_GITEA_REPOSITORY=taskflow-cicd-05 y la misma CONFIRM_GITEA_REPOSITORY" >&2
    exit 1
  }
fi

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
umask 077
GITEA_TOKEN=""
trap 'GITEA_TOKEN=""' EXIT

LAB_EXISTS=0
if [[ -e "$LAB" ]]; then
  [[ -d "$LAB" && -O "$LAB" ]] || die "ruta local insegura o ajena; se preserva $LAB"
  [[ -f "$LAB/$MARKER_NAME" ]] || die "falta la marca de propiedad; se preserva $LAB"
  grep -Fxq "$MARKER_VALUE" "$LAB/$MARKER_NAME" \
    || die "marca de propiedad inesperada; se preserva $LAB"
  LAB_EXISTS=1
fi

manifest_value() {
  local kind="$1"
  awk -F '\t' -v kind="$kind" '$1 == kind {print $2; exit}' "$MANIFEST"
}
manifest_has() {
  local kind="$1" expected="$2"
  awk -F '\t' -v kind="$kind" -v expected="$expected" \
    '$1 == kind && $2 == expected {found=1} END {exit !found}' "$MANIFEST"
}

if (( REMOTE_REQUESTED && ! LAB_EXISTS )); then
  echo "$LAB no existe: limpieza local ya realizada; no se consulta ni modifica Gitea."
  exit 0
fi

if (( REMOTE_REQUESTED )); then
  (( LAB_EXISTS )) || die "no existe el directorio/manifiesto; no se puede acreditar propiedad"
  [[ -f "$MANIFEST" ]] || die "falta el manifiesto live; no se borra ningún objeto remoto"
  command -v curl >/dev/null 2>&1 || die "curl no está disponible"
  command -v python3 >/dev/null 2>&1 || die "python3 no está disponible"
  command -v awk >/dev/null 2>&1 || die "awk no está disponible"
  REPO="$(manifest_value repo)"
  OWNERSHIP="$(manifest_value ownership)"
  [[ "$REPO" =~ ^[A-Za-z0-9_.-]+/taskflow-cicd-05$ ]] || die "repo inválido en el manifiesto"
  [[ "$OWNERSHIP" =~ ^taskflow-lab05-[0-9]+-[0-9]+-[0-9]+$ ]] \
    || die "ownership inválido en el manifiesto"
  [[ -f "$ENV_FILE" && ! -L "$ENV_FILE" && -O "$ENV_FILE" ]] \
    || die "archivo runtime ausente o inseguro: $ENV_FILE"
  # shellcheck source=/dev/null
  set -a
  source "$ENV_FILE"
  set +a
  GITEA_LOCAL_URL="${GITEA_LOCAL_URL:-http://localhost:3000}"
  GITEA_LOCAL_URL="${GITEA_LOCAL_URL%/}"
  [[ "$GITEA_LOCAL_URL" == "http://localhost:3000" ]] \
    || die "GITEA_LOCAL_URL debe ser http://localhost:3000"
  [[ -n "${GITEA_TOKEN:-}" ]] || die "falta GITEA_TOKEN; no se imprimió el archivo"
  API="$GITEA_LOCAL_URL/api/v1"
  AUTH="Authorization: token ${GITEA_TOKEN}"

  echo "OBJETO REMOTO EXACTO SOLICITADO (incluye sólo sus objetos hijos):"
  echo "  repositorio privado: $REPO"
  echo "  workflow: .gitea/workflows/taskflow-gitea-api.yml"
  manifest_has variable TASKFLOW_ENV && echo "  variable: TASKFLOW_ENV=lab"
  manifest_has secret TASKFLOW_DUMMY_SECRET \
    && echo "  secreto ficticio: TASKFLOW_DUMMY_SECRET (valor no leído ni mostrado)"
  RUN_IDS="$(awk -F '\t' '$1 == "run" {print $2}' "$MANIFEST")"
  if [[ -n "$RUN_IDS" ]]; then
    while IFS= read -r run_id; do
      [[ "$run_id" =~ ^[0-9]+$ ]] || die "run ID inválido; no se borra el repo"
      echo "  run propio incluido en el repo: $run_id (sin descargar logs)"
    done <<< "$RUN_IDS"
  fi
  echo "  ownership esperado: $OWNERSHIP"
  echo

  HTTP_CODE="$(curl --silent --show-error --connect-timeout 5 --max-time 60 \
    --request GET --output "$LAB/state/cleanup-repo.json" --write-out '%{http_code}' \
    --header "$AUTH" --header 'Accept: application/json' "$API/repos/$REPO")" \
    || die "no se pudo consultar $REPO; no se borró nada"
  case "$HTTP_CODE" in
    200)
      python3 - "$LAB/state/cleanup-repo.json" "$REPO" "$OWNERSHIP" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    repo = json.load(stream)
assert repo.get("full_name", "").casefold() == sys.argv[2].casefold(), "full_name no coincide"
assert repo.get("name") == "taskflow-cicd-05", "name no coincide"
assert repo.get("private") is True, "el repo ya no es privado"
assert repo.get("description") == f"Lab 05 Gitea API; ownership={sys.argv[3]}", "ownership no coincide"
PY
      DELETE_CODE="$(curl --silent --show-error --connect-timeout 5 --max-time 60 \
        --request DELETE --output "$LAB/state/cleanup-delete.json" --write-out '%{http_code}' \
        --header "$AUTH" "$API/repos/$REPO")" \
        || die "falló DELETE de $REPO; respuesta no mostrada"
      [[ "$DELETE_CODE" == "204" ]] \
        || die "DELETE de $REPO devolvió HTTP $DELETE_CODE; no se reintentó otro objeto"
      VERIFY_CODE="$(curl --silent --show-error --connect-timeout 5 --max-time 60 \
        --request GET --output "$LAB/state/cleanup-verify.json" --write-out '%{http_code}' \
        --header "$AUTH" "$API/repos/$REPO")" \
        || die "no se pudo reverificar $REPO"
      if [[ "$VERIFY_CODE" == "404" ]]; then
        echo "OK: $REPO y únicamente sus workflows/runs/variables/secretos fueron eliminados."
      else
        echo "ERROR: $REPO todavía responde HTTP $VERIFY_CODE tras DELETE" >&2
        CLEANUP_FAILED=1
      fi
      ;;
    404)
      echo "$REPO ya no existe: limpieza remota ya realizada."
      ;;
    *)
      die "la verificación de $REPO devolvió HTTP $HTTP_CODE; no se borró nada"
      ;;
  esac
fi

if (( CLEANUP_FAILED )); then
  echo "ERROR: limpieza remota incompleta; se preserva $LAB para diagnóstico." >&2
  exit 1
fi

if [[ "$KEEP_LOCAL" == "1" ]]; then
  echo "Estado local conservado por KEEP_LOCAL=1: $LAB"
elif (( LAB_EXISTS )); then
  if (( REMOTE_REQUESTED == 0 )) && [[ -s "$MANIFEST" ]]; then
    echo "AVISO: el manifiesto se eliminará con el directorio local."
    echo "       OWNER/taskflow-cicd-05 y sus objetos remotos NO se tocaron."
    echo "       Para borrado remoto verificado, ejecutá antes el modo live del MD."
  fi
  echo "Eliminando únicamente $LAB ($(du -sh "$LAB" 2>/dev/null | cut -f1)) ..."
  rm -rf -- "$LAB"
else
  echo "$LAB no existe: limpieza local ya realizada."
fi

if (( REMOTE_REQUESTED )); then
  echo "OK: limpieza selectiva completada; no se consultó ni modificó otro repo."
else
  echo "OK: limpieza local completada; Gitea no fue consultado ni modificado."
fi
