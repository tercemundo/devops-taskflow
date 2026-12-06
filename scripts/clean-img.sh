#!/usr/bin/env bash
# ============================================================================
# CLEAN-IMG — Cierra un módulo del curso y libera sólo las imágenes que ese
#             módulo introdujo y que ya nadie va a volver a necesitar.
# ============================================================================
#
# Uso:
#   bash scripts/clean-img.sh 02_docker              # muestra el plan (no borra)
#   bash scripts/clean-img.sh 02_docker --yes        # ejecuta
#   bash scripts/clean-img.sh 02_docker --yes --keep nginx:1.27-alpine
#
# Qué hace, en orden:
#   1. Corre los cleanup/*.cleanup.sh del módulo (contenedores, redes, volúmenes,
#      directorios /tmp/lab-*).
#   2. Borra las imágenes que introdujo ESTE módulo y que ningún módulo posterior
#      vuelve a usar. Las que reaparecen más adelante se conservan para no
#      obligar a descargarlas de nuevo.
#   3. Borra esas mismas imágenes DENTRO de los nodos k3d. Los labs de
#      Kubernetes no descargan en el Docker del host sino en el containerd de
#      cada nodo, así que hay dos lugares que limpiar.
#   4. Limpia la caché de build del host.
#
# CRITERIO (el punto importante)
#   No se borra "todo lo que no esté protegido": eso haría que cerrar el módulo 01
#   borre imágenes que en realidad descargó el 02. Se borra sólo lo que aparece
#   en la lista de ESTE módulo y no figura en ningún módulo POSTERIOR.
#
# INFRAESTRUCTURA QUE NUNCA SE BORRA
#   En el host:
#     - rancher/k3s*        nodos del clúster k3d
#     - ghcr.io/k3d-io/*    k3d-tools y k3d-proxy (el helper no figura "en uso")
#     - cualquier imagen usada por un contenedor vivo
#   Dentro de los nodos (todo lo que k3s necesita para levantar el clúster):
#     - rancher/*           pause, coredns, traefik, klipper, metrics-server,
#                           local-path-provisioner
#     - cualquier imagen usada por un pod vivo (incluye pods en Terminating)
#   Además, --keep agrega imágenes puntuales en el host.
#
# NO TOCA: el clúster k3d (nodos, volúmenes, namespaces), ni los .sh/.md del curso.
# ============================================================================
set -euo pipefail

MODULO="${1:-}"
shift || true
CONFIRMAR=0
EXTRA_KEEP=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes|-y) CONFIRMAR=1; shift ;;
    --keep)   EXTRA_KEEP+=("${2:?--keep necesita un valor}"); shift 2 ;;
    *) echo "Opción desconocida: $1" >&2; exit 1 ;;
  esac
done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"

if [[ -z "$MODULO" ]]; then
  echo "Uso: bash scripts/clean-img.sh <modulo> [--yes] [--keep imagen]" >&2
  mods=()
  # Esquema v3: 01/, 02/, 03/ en la raíz del repo.
  for d in "$ROOT"/[0-9][0-9]/; do
    [[ -d "$d" ]] && mods+=("$(basename "$d")")
  done
  # Esquema anterior: scripts/<nombre>/.
  for d in "$HERE"/[0-9][0-9]_*/; do
    [[ -d "$d" ]] && mods+=("$(basename "$d")")
  done
  echo "Módulos: ${mods[*]}" >&2
  exit 1
fi

case "$MODULO" in
  [0-9][0-9]|[0-9][0-9]_*) ;;
  *) echo "ERROR: nombre de módulo inesperado: $MODULO" >&2; exit 1 ;;
esac

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }

command -v docker >/dev/null 2>&1 || { echo "ERROR: docker no está disponible" >&2; exit 1; }
docker info >/dev/null 2>&1 || { echo "ERROR: el daemon de Docker no responde" >&2; exit 1; }

# Imágenes que introduce cada módulo (lo que los labs bajan o construyen).
# Se listan como prefijos/glob; '*' se expande con [[ == ]].
# Los módulos 01-03 usan el nombre corto (01/02/03); el resto, el nombre largo.
declare -A IMGS_MODULO=(
  [01]=""
  [02]="alpine:3.20 mariadb:11.4 python:3.12 python:3.12-slim
              taskflow-api:* tf-lab-*"
  [03]="busybox:1.36 mariadb:11.4 nginx:1.25-alpine nginx:1.27-alpine python:3.12-slim"
  [05_ansible]=""
  [06_cicd]="gitea/gitea:28.4.0 gitea/runner:5-dind python:3.12-alpine registry:2"
  [06_github_actions]=""
  [07_infraascode]=""
  [08_helm_gitops]="busybox:1.36 nginx:1.25-alpine"
  [09_hashicorp_vault]="hashicorp/vault:*"
  [10_app_integrador]="mariadb:11.4 taskflow-api:* taskflow-cicd-registry:*"
  [11_observabilidad]="busybox:1.36 curlimages/curl:8.10.1 python:3.12-alpine python:3.12-slim"
)

# Orden de los módulos, para saber qué viene "después".
# Observabilidad va al final: es el módulo más pesado (necesita 8 GB de RAM).
ORDEN=(01 02 03 05_ansible 06_cicd 06_github_actions
       07_infraascode 08_helm_gitops 09_hashicorp_vault 10_app_integrador
       11_observabilidad)

if [[ -z "${IMGS_MODULO[$MODULO]+x}" ]]; then
  echo "ERROR: módulo desconocido: $MODULO" >&2
  echo "Conocidos: ${!IMGS_MODULO[*]}" >&2
  exit 1
fi

# Índice de este módulo en el orden.
IDX=-1
for i in "${!ORDEN[@]}"; do
  [[ "${ORDEN[$i]}" == "$MODULO" ]] && IDX=$i
done
(( IDX >= 0 )) || { echo "ERROR: $MODULO no está en ORDEN" >&2; exit 1; }

# Imágenes de los módulos ANTERIORES (deberían haberse borrado al cerrar ese módulo).
ANTERIORES=""
for ((i = 0; i < IDX; i++)); do
  ANTERIORES+="${IMGS_MODULO[${ORDEN[$i]}]} "
done

# Imágenes de los módulos POSTERIORES: si una está en la lista, no se borra.
POSTERIORES=""
for ((i = IDX + 1; i < ${#ORDEN[@]}; i++)); do
  POSTERIORES+="${IMGS_MODULO[${ORDEN[$i]}]} "
done

matches() {  # matches <ref> <lista-de-patrones>
  local ref="$1" pat
  for pat in $2; do
    # shellcheck disable=SC2053  # glob intencional
    [[ "$ref" == $pat ]] && return 0
  done
  return 1
}

PROTEGIDAS="rancher/k3s* ghcr.io/k3d-io/*"
for k in "${EXTRA_KEEP[@]+"${EXTRA_KEEP[@]}"}"; do PROTEGIDAS+=" $k"; done

# ----------------------------------------------------------------------------
# 1) Cleanups del módulo
# ----------------------------------------------------------------------------
# Localizar la carpeta de cleanups. Los módulos 01-03 usan el esquema v3
# (<NN>/cleanup); el resto sigue en cleanup/<nombre>/.
CLEANUP_DIR=""
if [[ "$MODULO" =~ ^[0-9][0-9]$ ]]; then
  [[ -d "$ROOT/$MODULO/cleanup" ]] && CLEANUP_DIR="$ROOT/$MODULO/cleanup"
else
  [[ -d "$ROOT/cleanup/$MODULO" ]] && CLEANUP_DIR="$ROOT/cleanup/$MODULO"
fi

step "Cleanups de $MODULO"
if [[ -z "$CLEANUP_DIR" ]]; then
  warn "no hay carpeta de cleanup para $MODULO (el módulo no deja recursos propios)"
elif ! compgen -G "$CLEANUP_DIR/*.cleanup.sh" >/dev/null; then
  warn "cleanup/$MODULO existe pero no tiene .cleanup.sh"
else
  for c in "$CLEANUP_DIR"/*.cleanup.sh; do
    info "$(basename "$c" .cleanup.sh)"
    bash "$c" 2>&1 | grep -E "Eliminando|OK: limpieza|ERROR" | sed 's/^/      /' || true
  done
fi

# ----------------------------------------------------------------------------
# 2) Imágenes: decidir
# ----------------------------------------------------------------------------
EN_USO="$(docker ps -a --format '{{.Image}}' | sort -u)"
PROPIAS="${IMGS_MODULO[$MODULO]}"

step "Imágenes"

CONSERVAR=()
BORRAR=()
OTRAS=()

while IFS= read -r ref; do
  [[ -n "$ref" ]] || continue
  case "$ref" in '<none>:'*) continue ;; esac

  if matches "$ref" "$PROTEGIDAS"; then
    CONSERVAR+=("$ref|infraestructura")
  elif grep -qxF "$ref" <<<"$EN_USO"; then
    CONSERVAR+=("$ref|en uso")
  elif matches "$ref" "$PROPIAS"; then
    if matches "$ref" "$POSTERIORES"; then
      CONSERVAR+=("$ref|la necesita un módulo posterior")
    else
      BORRAR+=("$ref")
    fi
  elif matches "$ref" "$POSTERIORES"; then
    CONSERVAR+=("$ref|la necesita un módulo posterior")
  elif matches "$ref" "$ANTERIORES"; then
    OTRAS+=("$ref|sobró de un módulo anterior")
  else
    OTRAS+=("$ref|de otro origen")
  fi
done < <(docker images --format '{{.Repository}}:{{.Tag}}' | sort -u)

printf '\n  \033[32mSE CONSERVA\033[0m\n'
if (( ${#CONSERVAR[@]} )); then
  for e in "${CONSERVAR[@]}"; do
    printf '    %-50s (%s)\n' "${e%%|*}" "${e##*|}"
  done
else
  echo "    (nada)"
fi

printf '\n  \033[31mSE BORRA\033[0m  (introducidas por %s, sin uso posterior)\n' "$MODULO"
if (( ${#BORRAR[@]} )); then
  for r in "${BORRAR[@]}"; do printf '    %s\n' "$r"; done
else
  echo "    (nada)"
fi

if (( ${#OTRAS[@]} )); then
  printf '\n  \033[33mNO SE TOCA\033[0m  (no corresponde a este módulo)\n'
  for r in "${OTRAS[@]}"; do
    printf '    %-50s (%s)\n' "${r%%|*}" "${r##*|}"
  done
fi

CACHE="$(docker system df --format '{{.Type}} {{.Size}}' 2>/dev/null | awk '/Build Cache/{print $3}')"
printf '\n  caché de build a limpiar: %s\n' "${CACHE:-0B}"

# ----------------------------------------------------------------------------
# 2b) Imágenes DENTRO de los nodos k3d (containerd de k3s)
# ----------------------------------------------------------------------------
# Los labs de Kubernetes no descargan en el Docker del host: k3s baja las
# imágenes adentro de cada nodo, así que hay que limpiar en los dos lugares.
# El criterio es el mismo (sólo lo propio del módulo, nunca lo que usa un
# módulo posterior), pero la infraestructura a proteger es otra: rancher/*
# (pause, coredns, traefik, klipper, metrics-server, local-path-provisioner).
NODE_BORRAR=()
NODE_CONSERVAR=()
NODE_OTRAS=()
NODES=()
CLUSTER_OK=0

if command -v k3d >/dev/null 2>&1 && k3d cluster list 2>/dev/null | grep -q '^tf-lab'; then
  CLUSTER_OK=1
  while IFS= read -r n; do
    [[ -n "$n" ]] && NODES+=("$n")
  done < <(docker ps --format '{{.Names}}' | grep -E '^k3d-tf-lab-(server|agent)-[0-9]+$' | sort)
fi

# Lista "ref<TAB>en_uso(0|1)" de las imágenes de un nodo.
node_images() {
  local nodo="$1"
  docker exec "$nodo" sh -c 'crictl images -o json; printf "\n---SEP---\n"; crictl ps -a -o json' 2>/dev/null \
    | python3 -c '
import json, sys

raw = sys.stdin.read()
if "---SEP---" not in raw:
    sys.exit(0)
imgs_txt, ps_txt = raw.split("---SEP---", 1)

def load(t):
    try:
        return json.loads(t or "{}")
    except Exception:
        return {}

imgs = load(imgs_txt).get("images", []) or []
pods = load(ps_txt).get("containers", []) or []

usados = set()
for c in pods:
    ref = c.get("imageRef") or ""
    if ref:
        usados.add(ref)
    img = c.get("image")
    if isinstance(img, str) and img:
        usados.add(img)
    elif isinstance(img, dict):
        for t in img.get("repoTags") or []:
            usados.add(t)
blob = "\n".join(usados)

def norm(r):
    for pre in ("docker.io/library/", "docker.io/"):
        if r.startswith(pre):
            return r[len(pre):]
    return r

vistos = set()
for i in imgs:
    tags = [t for t in (i.get("repoTags") or []) if t and "<none>" not in t]
    if not tags:
        continue
    iid = i.get("id") or ""
    en_uso = any(t in usados for t in tags) or (iid and iid in blob)
    for t in tags:
        r = norm(t)
        if r in vistos:
            continue
        vistos.add(r)
        print("%s\t%d" % (r, 1 if en_uso else 0))
'
}

PROTEGIDAS_NODO="rancher/* docker.io/rancher/*"

if (( CLUSTER_OK )) && (( ${#NODES[@]} > 0 )); then
  step "Imágenes dentro de los nodos k3d"
  for nodo in "${NODES[@]}"; do
    if ! docker exec "$nodo" crictl images >/dev/null 2>&1; then
      warn "$nodo: crictl no responde, se omite"
      continue
    fi
    while IFS=$'\t' read -r ref en_uso; do
      [[ -n "$ref" ]] || continue
      if matches "$ref" "$PROTEGIDAS_NODO"; then
        continue
      elif [[ "$en_uso" == "1" ]]; then
        NODE_CONSERVAR+=("$nodo|$ref|en uso")
      elif matches "$ref" "$PROPIAS"; then
        if matches "$ref" "$POSTERIORES"; then
          NODE_CONSERVAR+=("$nodo|$ref|la necesita un módulo posterior")
        else
          NODE_BORRAR+=("$nodo|$ref")
        fi
      elif matches "$ref" "$POSTERIORES"; then
        NODE_CONSERVAR+=("$nodo|$ref|la necesita un módulo posterior")
      else
        NODE_OTRAS+=("$nodo|$ref|no corresponde a este módulo")
      fi
    done < <(node_images "$nodo")
  done

  if (( ${#NODE_BORRAR[@]} )); then
    printf '\n  \033[31mSE BORRA DE LOS NODOS\033[0m\n'
    for e in "${NODE_BORRAR[@]}"; do
      printf '    %-22s %s\n' "${e%%|*}" "${e##*|}"
    done
  else
    printf '\n  \033[31mSE BORRA DE LOS NODOS\033[0m  (nada)\n'
  fi
  if (( ${#NODE_CONSERVAR[@]} )); then
    printf '\n  \033[32mSE CONSERVA EN LOS NODOS\033[0m\n'
    for e in "${NODE_CONSERVAR[@]}"; do
      IFS='|' read -r n r m <<<"$e"
      printf '    %-22s %-42s (%s)\n' "$n" "$r" "$m"
    done
  fi
  if (( ${#NODE_OTRAS[@]} )); then
    printf '\n  \033[33mNO SE TOCA EN LOS NODOS\033[0m  (no corresponde a este módulo)\n'
    for e in "${NODE_OTRAS[@]}"; do
      IFS='|' read -r n r m <<<"$e"
      printf '    %-22s %s\n' "$n" "$r"
    done
  fi
else
  step "Imágenes dentro de los nodos k3d"
  info "sin clúster tf-lab: no hay nodos que limpiar"
fi

# ----------------------------------------------------------------------------
# 3) Confirmación y ejecución
# ----------------------------------------------------------------------------
if (( ! CONFIRMAR )); then
  step "Simulación (no se borró nada)"
  info "para ejecutar:  bash scripts/clean-img.sh $MODULO --yes"
  exit 0
fi

step "Ejecutando"
BORRADAS=0
FALLIDAS=0
for r in "${BORRAR[@]+"${BORRAR[@]}"}"; do
  if docker rmi "$r" >/dev/null 2>&1; then
    info "borrada: $r"
    BORRADAS=$((BORRADAS + 1))
  else
    warn "no se pudo borrar: $r (¿la usa un contenedor?)"
    FALLIDAS=$((FALLIDAS + 1))
  fi
done

if (( BORRADAS > 0 )); then
  info "limpiando caché de build..."
  docker builder prune -f >/dev/null 2>&1 || warn "no se pudo limpiar la caché de build"
  docker image prune -f >/dev/null 2>&1 || true
fi

# Borrar las imágenes de los nodos, agrupadas por nodo.
NODE_BORRADAS=0
NODE_FALLIDAS=0
if (( ${#NODE_BORRAR[@]} )); then
  step "Borrando imágenes de los nodos"
  declare -A POR_NODO=()
  for e in "${NODE_BORRAR[@]}"; do
    n="${e%%|*}"; r="${e##*|}"
    POR_NODO["$n"]+="$r "
  done
  for nodo in "${!POR_NODO[@]}"; do
    for r in ${POR_NODO[$nodo]}; do
      if docker exec "$nodo" crictl rmi "$r" >/dev/null 2>&1; then
        info "$nodo: borrada $r"
        NODE_BORRADAS=$((NODE_BORRADAS + 1))
      else
        warn "$nodo: no se pudo borrar $r"
        NODE_FALLIDAS=$((NODE_FALLIDAS + 1))
      fi
    done
  done
fi

step "Resultado"
info "imágenes borradas (host): $BORRADAS"
info "imágenes borradas (nodos): $NODE_BORRADAS"
(( FALLIDAS > 0 )) && warn "no se pudieron borrar en el host: $FALLIDAS"
(( NODE_FALLIDAS > 0 )) && warn "no se pudieron borrar en los nodos: $NODE_FALLIDAS"
printf '\n  disco:\n'
df -h / | awk 'NR==2{printf "    %s usados de %s (%s)\n", $3, $2, $5}'
printf '  imágenes restantes (host):\n'
docker images --format '    {{.Repository}}:{{.Tag}}  {{.Size}}'

echo
echo "Módulo $MODULO cerrado."
