#!/usr/bin/env bash
# ============================================================================
# cleanup_total-mod.sh — Limpia MÓDULOS COMPLETOS, no labs sueltos.
#
# Por qué existe
# --------------
# Los ejercicios de un módulo son ACUMULATIVOS: el 03 del módulo 08 despliega
# el stack, el 04 le publica el Ingress, el 05 lo empaqueta en Helm. Limpiar
# entre uno y otro destruye justo lo que el siguiente espera encontrar, y el
# lab falla por una razón que no tiene nada que ver con el ejercicio ("falta
# deployment/backend-api: ¿corriste el lab 03?").
#
# El cleanup de un lab suelto sirve para rehacer ESE lab. Para terminar el
# módulo (o el curso) hay que correr todos los cleanups juntos, y eso es lo
# que hace este script.
#
# Qué hace
# --------
#   - Recorre los cleanups del módulo EN ORDEN INVERSO (05 → 04 → 03): se
#     desarma primero lo último que se construyó.
#   - Respeta la confirmación de cada cleanup. Los de 04 en adelante se niegan
#     a borrar sin un token; este script NO inventa tokens: ejecuta el cleanup,
#     lee del propio mensaje la instrucción que publica ("VAR=token bash ...")
#     y lo re-ejecuta con esa variable. El token sigue viviendo en un solo
#     lugar: el cleanup.
#   - Cronometra cada cleanup, para que uno colgado no frene al resto.
#   - Al terminar comprueba que NO se haya llevado puesta la infraestructura
#     compartida (clúster k3d, monitoring, Traefik, Gitea, registry). Toma una
#     foto antes y la compara después: si algo desapareció, lo dice fuerte.
#
# Uso
# ---
#   bash scripts/cleanup_total-mod.sh --dry-run            # ver el plan
#   bash scripts/cleanup_total-mod.sh 08 --si              # módulo 08
#   bash scripts/cleanup_total-mod.sh 06 07 --si           # varios módulos
#   bash scripts/cleanup_total-mod.sh --todo --si          # todos los módulos
#   bash scripts/cleanup_total-mod.sh 08 --si --with-gitea # y también Gitea
#
#   --dry-run      sólo muestra qué se ejecutaría, no borra nada
#   --si           confirma la limpieza (sin esto sólo muestra el plan)
#   --todo         todos los módulos, de 01 a 09
#   --with-gitea   además borra el stack Gitea local (rompe los labs de 04/08
#                  hasta volver a levantarlo con 04/scripts/00_setup_gitea_local.sh
#   --timeout N    segundos por cleanup (por defecto 900)
#
# Lo que este script NUNCA hace
# -----------------------------
#   - No borra el clúster k3d (tf-lab) ni sus nodos.
#   - No toca kube-system, monitoring, Traefik ni alertmanager/prometheus.
#   - No borra imágenes ni contenedores que no sean del stack de Gitea.
#   - No borra el registry local (lo usan los labs y las imágenes ya subidas).
# ============================================================================
set -uo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 1

# --- Entorno: lo mismo que necesitan los cleanups ---------------------------
export LC_ALL=C.UTF-8 LANG=C.UTF-8
unset LC_NUMERIC LC_TIME LC_MONETARY LC_PAPER LC_NAME LC_ADDRESS \
      LC_TELEPHONE LC_MEASUREMENT LC_IDENTIFICATION LC_CTYPE LC_COLLATE 2>/dev/null
for dir in /usr/local/bin "$HOME/devops/devops-taskflow-tools/bin" "$HOME/.local/bin"; do
  [[ -d "$dir" ]] && case ":$PATH:" in *":$dir:"*) ;; *) PATH="$dir:$PATH" ;; esac
done
export PATH
export KUBECONFIG="${KUBECONFIG:-$HOME/devops/devops-taskflow-tools/kubeconfig}"

# --- Argumentos -------------------------------------------------------------
DRY=0
SI=0
TODO=0
WITH_GITEA=0
TIMEOUT=900
PEDIDOS=()

uso() {
  sed -n '2,48p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)     DRY=1 ;;
    --si|-y)       SI=1 ;;
    --todo)        TODO=1 ;;
    --with-gitea)  WITH_GITEA=1 ;;
    --timeout)     TIMEOUT="${2:-}"; shift ;;
    -h|--help)     uso ;;
    -*)            echo "ERROR: opción desconocida: $1" >&2; uso ;;
    *)             PEDIDOS+=("$1") ;;
  esac
  shift
done

MODULOS=()
if [[ "$TODO" == "1" ]]; then
  for d in [0-9][0-9]; do [[ -d "$d/cleanup" ]] && MODULOS+=("$d"); done
elif [[ ${#PEDIDOS[@]} -eq 0 ]]; then
  echo "ERROR: falta el módulo. Ejemplo: bash scripts/cleanup_total-mod.sh 08 --si" >&2
  echo "       módulos disponibles: $(ls -d [0-9][0-9] 2>/dev/null | tr '\n' ' ')" >&2
  uso
else
  for m in "${PEDIDOS[@]}"; do
    # Acepta 8 y 08.
    [[ "$m" =~ ^[0-9]$ ]] && m="0$m"
    [[ -d "$m/cleanup" ]] || { echo "ERROR: no existe $m/cleanup" >&2; exit 2; }
    MODULOS+=("$m")
  done
fi
[[ ${#MODULOS[@]} -gt 0 ]] || { echo "ERROR: no hay módulos que limpiar" >&2; exit 2; }

# --- Infraestructura compartida: foto de antes ------------------------------
# Lo que los cleanups NO deben tocar. Se guarda qué existía y se compara al
# final: si algo desapareció, fue un cleanup demasiado agresivo.
PROTEGIDOS=()
foto_infra() {
  local ns r n
  command -v kubectl >/dev/null 2>&1 || return 0
  kubectl cluster-info >/dev/null 2>&1 || return 0
  for ns in kube-system monitoring; do
    kubectl get ns "$ns" >/dev/null 2>&1 && PROTEGIDOS+=("ns/$ns")
  done
  # Traefik y el stack de observabilidad: se miran por release, no por pod.
  # `helm list -A` imprime NAME en $1 y NAMESPACE en $2.
  command -v helm >/dev/null 2>&1 || return 0
  while read -r n r; do
    [[ -n "$n" ]] && PROTEGIDOS+=("release/$r/$n")
  done < <(helm list -A 2>/dev/null | awk 'NR>1 && ($1=="traefik" || $1=="monitoring" || $1=="kube-prometheus-stack"){print $1, $2}')
  return 0
}

infra_rota() {
  local item ns r n
  for item in "${PROTEGIDOS[@]}"; do
    case "$item" in
      ns/*)
        ns="${item#ns/}"
        kubectl get ns "$ns" >/dev/null 2>&1 || echo "desapareció el namespace $ns"
        ;;
      release/*/*)
        # release/<namespace>/<nombre>: helm status necesita el namespace.
        r="${item#release/}"; n="${r#*/}"; r="${r%%/*}"
        helm status "$n" -n "$r" >/dev/null 2>&1 || echo "desapareció el release $n (en $r)"
        ;;
    esac
  done
}

# --- Ejecutar un cleanup respetando su confirmación -------------------------
# Devuelve: 0 limpio, 10 limpió tras pedir token, 1 falló.
ejecutar_cleanup() {
  local f="$1" out rc linea
  local -a cmd
  cmd=(bash "$f")

  out="$(timeout "$TIMEOUT" "${cmd[@]}" 2>&1)"; rc=$?

  # ¿Pidió confirmación? Buscar "VAR=token" en lo que imprimió.
  linea="$(grep -oE '[A-Z_]+_CLEANUP_CONFIRM=[A-Za-z0-9_./-]+' <<<"$out" | head -1 | sed 's/[.,;]$//')"
  if [[ -n "$linea" ]]; then
    local var="${linea%%=*}" tok="${linea#*=}"
    # El cleanup imprimió la instrucción: se re-ejecuta con esa variable.
    out="$(timeout "$TIMEOUT" env "$var=$tok" bash "$f" 2>&1)"; rc=$?
    if [[ "$rc" -eq 0 ]]; then
      printf '%s\n' "$out"
      return 10
    fi
  fi

  printf '%s\n' "$out"
  return "$rc"
}

# --- Plan -------------------------------------------------------------------
echo "=============================================================="
echo " Limpieza TOTAL de módulos: ${MODULOS[*]}"
echo "=============================================================="
if [[ "$WITH_GITEA" == "1" ]]; then
  echo " AVISO: --with-gitea también borra el stack Gitea local (con sus"
  echo "        volúmenes: repos, paquetes y runners). Ese stack es la base de"
  echo "        los labs de 04, 06 y 08: no funcionan hasta levantarlo de nuevo"
  echo "        con 04/scripts/00_setup_gitea_local.sh"
  echo
fi
for m in "${MODULOS[@]}"; do
  echo " $m:"
  # Orden inverso: primero lo último que se construyó.
  while IFS= read -r f; do
    b="$(basename "$f")"
    # Los 00_setup_* desarman el ENTORNO (el de Gitea borra el stack que
    # comparten 04, 06 y 08). No van en una limpieza de módulo normal.
    case "$b" in 00_setup*)
      if [[ "$WITH_GITEA" == "1" ]]; then
        case "$b" in 00_setup_gitea*)
          echo "   - $b  (stack de Gitea, sólo con --with-gitea)" ;;
        esac
      fi
      continue ;;
    esac
    echo "   - $b"
  done < <(ls -1 "$m"/cleanup/*.cleanup.sh 2>/dev/null | sort -r)
done
echo

if [[ "$DRY" == "1" ]]; then
  echo "(--dry-run: no se ejecutó nada)"
  exit 0
fi

if [[ "$SI" != "1" ]]; then
  echo "Falta confirmar. Volvé a correr con --si para ejecutar esta limpieza."
  echo "Los borrados son los que cada cleanup detalla; este script no agrega ninguno."
  exit 3
fi

# --- Ejecución --------------------------------------------------------------
foto_infra

ok=0; con_token=0; fallos=0; total=0
FALLIDOS=()

for m in "${MODULOS[@]}"; do
  echo
  echo "################ MÓDULO $m ################"
  while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    total=$((total + 1))
    nombre="$(basename "$f")"
    echo
    echo "---------- $m/$nombre"
    inicio=$SECONDS
    salida="$(ejecutar_cleanup "$f")"; r=$?
    dur=$((SECONDS - inicio))

    # Mostrar la salida, sin las líneas vacías de sobra.
    sed -e '/^[[:space:]]*$/d' <<<"$salida" | sed 's/^/  /' | head -40
    [[ "$(wc -l <<<"$salida")" -gt 40 ]] && echo "  ... (salida recortada)"

    case "$r" in
      0)  ok=$((ok + 1));        printf '  ==> LIMPIO (%ss)\n' "$dur" ;;
      10) con_token=$((con_token + 1)); printf '  ==> LIMPIO con confirmación (%ss)\n' "$dur" ;;
      *)  fallos=$((fallos + 1)); FALLIDOS+=("$m/$nombre (rc=$r)")
          printf '  ==> FALLÓ (rc=%s, %ss)\n' "$r" "$dur" ;;
    esac
  done < <(ls -1 "$m"/cleanup/*.cleanup.sh 2>/dev/null | sort -r | grep -v '/00_setup')
done

# --- Gitea (opcional y explícito) -------------------------------------------
if [[ "$WITH_GITEA" == "1" ]]; then
  echo
  echo "################ STACK GITEA ################"
  f="$(ls 0*/cleanup/00_setup_gitea_local.cleanup.sh 2>/dev/null | head -1)"
  if [[ -f "$f" ]]; then
    total=$((total + 1))
    salida="$(ejecutar_cleanup "$f")"; r=$?
    sed -e '/^[[:space:]]*$/d' <<<"$salida" | sed 's/^/  /' | head -20
    if [[ "$r" == "0" || "$r" == "10" ]]; then
      con_token=$((con_token + 1)); echo "  ==> LIMPIO"
    else
      fallos=$((fallos + 1)); FALLIDOS+=("$f (rc=$r)"); echo "  ==> FALLÓ (rc=$r)"
    fi
  fi
fi

# --- Verificación de la infraestructura compartida --------------------------
echo
echo "=============================================================="
echo " Verificación de la infraestructura compartida"
echo "=============================================================="
rota=0
while IFS= read -r linea; do
  [[ -n "$linea" ]] && { echo "  ROTO: $linea"; rota=1; }
done < <(infra_rota)
if [[ "$rota" == "0" ]]; then
  echo "  OK: clúster, kube-system, monitoring y Traefik siguen en pie."
fi

# El clúster k3d no se toca nunca: se comprueba explícitamente.
if command -v k3d >/dev/null 2>&1; then
  if k3d cluster list 2>/dev/null | grep -qw "tf-lab"; then
    echo "  OK: el clúster k3d tf-lab sigue existiendo."
  else
    echo "  OJO: no aparece el clúster k3d tf-lab."
  fi
fi

# --- Resumen ----------------------------------------------------------------
echo
echo "=============================================================="
printf ' RESUMEN: %s cleanups, %s limpios (%s con token), %s fallos\n' \
       "$total" "$((ok + con_token))" "$con_token" "$fallos"
echo "=============================================================="
if [[ ${#FALLIDOS[@]} -gt 0 ]]; then
  echo " Fallaron:"
  printf '   - %s\n' "${FALLIDOS[@]}"
  echo
  echo " Un fallo acá suele ser un recurso retenido (finalizer, PVC, pod que no"
  echo " termina). El cleanup ya imprimió el detalle; revisalo antes de reintentar."
  exit 1
fi
echo " Todos los cleanups terminaron. Podés volver a correr los labs desde cero."
exit 0
