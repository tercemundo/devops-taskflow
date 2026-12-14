#!/usr/bin/env bash
# ============================================================================
# cleanup_total_10_16.sh — Limpia SOLO los laboratorios 10 a 16 del módulo 03
#
# Por qué existe
# --------------
# Los labs 10-16 son el bloque nuevo del módulo (pods, ciclo de vida, viaje
# del Pod, self-healing, HPA, StatefulSet y DaemonSet). Para terminar ese
# bloque hay que correr sus 7 cleanups juntos, en orden inverso (16 → 10),
# sin tocar los labs 01-09 del módulo.
#
# Uso
# ---
#   bash 03/cleanup_total_10_16.sh --dry-run    # ver el plan, no borra nada
#   bash 03/cleanup_total_10_16.sh --si         # ejecuta la limpieza
#
# Si lo que querés es limpiar el MÓDULO COMPLETO (01-16), usá:
#   bash scripts/cleanup_total-mod.sh 03 --si
#
# Lo que este script NUNCA hace
# -----------------------------
#   - No borra el clúster k3d (tf-lab) ni sus nodos.
#   - No toca los labs 01-09 ni sus namespaces.
#   - No toca kube-system, monitoring, Traefik ni el registry local.
# ============================================================================
set -uo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 1

for dir in /usr/local/bin "$HOME/devops-taskflow-tools/bin" "$HOME/.local/bin"; do
  [[ -d "$dir" ]] && case ":$PATH:" in *":$dir:"*) ;; *) PATH="$dir:$PATH" ;; esac
done
export PATH
export KUBECONFIG="${KUBECONFIG:-$HOME/devops-taskflow-tools/kubeconfig}"

LABS=(
  16_lab_daemonset_agente_por_nodo
  15_lab_statefulset_identidad_y_dns
  14_lab_hpa_carga_simulada
  13_lab_pod_vs_deployment_selfhealing
  12_lab_viaje_del_pod_events_y_logs
  11_lab_ciclo_de_vida_pod
  10_lab_pods_basicos
)
CLEANUP_DIR="03/cleanup"

DRY=0
SI=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --si|-y)   SI=1 ;;
    -h|--help)
      sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "ERROR: opción desconocida: $1" >&2; exit 2 ;;
  esac
  shift
done

echo "=============================================================="
echo " Limpieza TOTAL de los laboratorios 10-16 (módulo 03)"
echo "=============================================================="
faltantes=0
for lab in "${LABS[@]}"; do
  if [[ -f "$CLEANUP_DIR/$lab.cleanup.sh" ]]; then
    echo " - $lab.cleanup.sh"
  else
    echo " FALTA: $CLEANUP_DIR/$lab.cleanup.sh"
    faltantes=1
  fi
done
echo
if (( faltantes )); then
  echo "Hay cleanups faltantes; no se ejecuta nada."
  exit 2
fi
if (( DRY )); then
  echo "(--dry-run: no se ejecutó nada)"
  exit 0
fi
if (( ! SI )); then
  echo "Falta confirmar. Volvé a correr con --si para ejecutar esta limpieza."
  echo "Los borrados son los que cada cleanup detalla; este script no agrega ninguno."
  exit 3
fi

ok=0
fallos=0
FALLIDOS=()
for lab in "${LABS[@]}"; do
  f="$CLEANUP_DIR/$lab.cleanup.sh"
  echo
  echo "---------- $f"
  inicio=$SECONDS
  salida="$(timeout 900 bash "$f" 2>&1)"; r=$?
  sed -e '/^[[:space:]]*$/d' <<<"$salida" | sed 's/^/  /' | head -40
  [[ "$(wc -l <<<"$salida")" -gt 40 ]] && echo "  ... (salida recortada)"
  if (( r == 0 )); then
    ok=$((ok + 1))
    printf '  ==> LIMPIO (%ss)\n' "$((SECONDS - inicio))"
  else
    fallos=$((fallos + 1))
    FALLIDOS+=("$lab (rc=$r)")
    printf '  ==> FALLÓ (rc=%s, %ss)\n' "$r" "$((SECONDS - inicio))"
  fi
done

echo
echo "=============================================================="
printf ' RESUMEN: %s cleanups, %s limpios, %s fallos\n' \
       "${#LABS[@]}" "$ok" "$fallos"
echo "=============================================================="
if (( fallos )); then
  printf '   - %s\n' "${FALLIDOS[@]}"
  echo " Un fallo suele ser un recurso retenido (finalizer, PVC, pod que no"
  echo " termina); el cleanup ya imprimió el detalle. Revisalo y reintentá."
  exit 1
fi
echo " Bloque 10-16 limpio. Los labs 01-09 no se tocaron."
echo " (Para limpiar el módulo completo: bash scripts/cleanup_total-mod.sh 03 --si)"
exit 0
