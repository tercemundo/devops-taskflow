#!/usr/bin/env bash
# ============================================================================
# RECORD-MODULO — Graba los ascii-cinema (.cast) de todos los labs de un módulo
# ============================================================================
#
# Uso:
#   bash scripts/record-modulo.sh 07              # todos los labs del módulo
#   bash scripts/record-modulo.sh 07 02 03        # sólo esos
#   bash scripts/record-modulo.sh 08 --keep       # deja el módulo montado
#
# Por qué existe, si ya está record-lab.sh
# ----------------------------------------
# record-lab.sh limpia el lab antes de grabarlo. Para un lab suelto está bien,
# pero los módulos 06 y 08 son ACUMULATIVOS: el 04 del 08 publica el Ingress
# del stack que desplegó el 03, y el 05 lo empaqueta en Helm. Si se limpia
# entre uno y otro, la grabación del siguiente muestra un error que no tiene
# nada que ver con el ejercicio.
#
# Este script hace lo mismo que run-modulo.sh: limpia el módulo una vez al
# principio, encadena los labs en los módulos acumulativos y limpia al final.
# La diferencia es que en vez de validar, graba.
#
# Requisitos: asciinema en ~/devops-taskflow-tools/venvs/asciinema (lo crea
# setup-debian.sh). El escenario se rehace desde cero.
# ============================================================================
set -uo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 1

MOD="${1:-}"
[[ -n "$MOD" ]] || {
  echo "Uso: bash scripts/record-modulo.sh <modulo> [labs...] [--keep]" >&2
  echo "  módulos: $(ls -d [0-9][0-9] 2>/dev/null | tr '\n' ' ')" >&2
  exit 2
}
shift
[[ -d "$MOD/scripts" ]] || { echo "ERROR: no existe $MOD/scripts" >&2; exit 1; }

SOLO=()
MANTENER=0
for arg in "$@"; do
  case "$arg" in
    --keep) MANTENER=1 ;;
    *) SOLO+=("$arg") ;;
  esac
done

# Mismo entorno que los labs: locale que Ansible acepta y PATH completo.
export LC_ALL=C.UTF-8 LANG=C.UTF-8
unset LC_NUMERIC LC_TIME LC_MONETARY LC_PAPER LC_NAME LC_ADDRESS \
      LC_TELEPHONE LC_MEASUREMENT LC_IDENTIFICATION LC_CTYPE LC_COLLATE 2>/dev/null
for dir in /usr/local/bin "$HOME/devops-taskflow-tools/bin" "$HOME/.local/bin"; do
  [[ -d "$dir" ]] && case ":$PATH:" in *":$dir:"*) ;; *) PATH="$dir:$PATH" ;; esac
done
export PATH
export KUBECONFIG="${KUBECONFIG:-$HOME/devops-taskflow-tools/kubeconfig}"

ASCIINEMA="${ASCIINEMA:-$HOME/devops-taskflow-tools/venvs/asciinema/bin/asciinema}"
[[ -x "$ASCIINEMA" ]] || { echo "ERROR: falta asciinema en $ASCIINEMA" >&2; exit 1; }

MODULOS_ACUMULATIVOS="06 08"
es_acumulativo() {
  local m="$1"
  case " $MODULOS_ACUMULATIVOS " in *" $m "*) return 0 ;; esac
  return 1
}

# Ejecuta un cleanup respetando la confirmación que él mismo publica.
limpiar_uno() {
  local c="$1" out linea
  out="$(bash "$c" 2>&1)" || true
  linea="$(grep -oE '[A-Z_]+_CLEANUP_CONFIRM=[A-Za-z0-9_./-]+' <<<"$out" | head -1 | sed 's/[.,;]$//')"
  if [[ -n "$linea" ]]; then
    env "$linea" bash "$c" >/dev/null 2>&1 || true
  fi
}

limpiar_modulo() {
  local c
  for c in "$MOD"/cleanup/*.cleanup.sh; do
    [[ -f "$c" ]] || continue
    # Los 00_setup_* desarman el ENTORNO, no un ejercicio: el de Gitea hace
    # `docker compose down -v` y se lleva el stack que comparten los módulos
    # 04, 06 y 08. Limpiar un módulo no debe borrar la infraestructura base;
    # eso es una decisión explícita (cleanup_total-mod.sh --with-gitea).
    case "$(basename "$c")" in 00_setup*) continue ;; esac
    limpiar_uno "$c"
  done
}

# Posproceso del cast: ritmo de lectura. Los labs corren en décimas de segundo
# y sin esto la reproducción es instantánea e ilegible.
ritmar() {
  python3 - "$1" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
seg_char, delta_min, delta_max = 0.008, 0.05, 0.60
lineas = path.read_text(encoding="utf-8").splitlines()
if not lineas:
    raise SystemExit("cast vacío")
header = json.loads(lineas[0])
salida = [json.dumps(header, ensure_ascii=False)]
t = 0.0
for ln in lineas[1:]:
    if not ln.strip():
        continue
    try:
        ev = json.loads(ln)
    except json.JSONDecodeError:
        continue
    if not isinstance(ev, list) or len(ev) < 3:
        continue
    tipo, data = ev[1], ev[2]
    if tipo == "o":
        t += min(delta_max, max(delta_min, len(data) * seg_char))
    salida.append(json.dumps([round(t, 4), tipo, data], ensure_ascii=False))
path.write_text("\n".join(salida) + "\n", encoding="utf-8")
print(f"{len(salida) - 1} eventos, {t:.1f}s")
PY
}

grabar() {  # grabar <lab>
  local lab="$1"
  local script="$MOD/scripts/$lab.sh"
  local answers="$MOD/soluciones/$lab.answers.sh"
  local cast="$MOD/soluciones/$lab.cast"

  if [[ ! -f "$answers" ]]; then
    printf '  SALTA  %-52s (no hay answers)\n' "$lab"
    return 2
  fi

  echo
  echo "  --- $lab"
  bash "$script" >/dev/null 2>&1 || { printf '  FALLA  %-52s (el generador falló)\n' "$lab"; return 1; }

  TERM=xterm-256color GIT_PAGER=cat PAGER=cat SYSTEMD_PAGER=cat \
  GIT_TERMINAL_PROMPT=0 \
  "$ASCIINEMA" rec --overwrite --quiet \
    --title "TaskFlow - $MOD/$lab" \
    --cols 100 --rows 32 --idle-time-limit 2 \
    --command "bash '$answers'" "$cast" >/dev/null 2>&1

  if [[ ! -s "$cast" ]]; then
    printf '  FALLA  %-52s (asciinema no escribió el cast)\n' "$lab"
    return 1
  fi
  printf '  OK     %-52s %s\n' "$lab" "$(ritmar "$cast" 2>/dev/null || echo '?')"
  return 0
}

SEQ=0
es_acumulativo "$MOD" && SEQ=1

ok=0; fallos=0; saltados=0; primer=1
echo "=== grabando módulo $MOD ==="
[[ "$SEQ" == "1" ]] && echo "  (acumulativo: los labs se encadenan, no se limpia entre ellos)"

for s in "$MOD"/scripts/*.sh; do
  [[ -f "$s" ]] || continue
  lab="$(basename "$s" .sh)"
  case "$lab" in *.test) continue ;; esac

  # Los 00_setup_* preparan el entorno; no son ejercicios y no llevan cast.
  case "$lab" in 00_setup*) continue ;; esac

  if [[ ${#SOLO[@]} -gt 0 ]]; then
    elegido=0
    for sel in "${SOLO[@]}"; do
      case "$lab" in "$sel"|"$sel"_*|"$sel"*) elegido=1; break ;; esac
    done
    [[ "$elegido" == "1" ]] || continue
  fi

  if [[ "$SEQ" == "1" ]]; then
    [[ "$primer" == "1" ]] && { echo "  limpiando el módulo..."; limpiar_modulo; primer=0; }
  else
    # Módulos no acumulativos: se limpia el módulo ENTERO antes de cada lab,
    # no sólo el suyo. Varios labs comparten recursos (los dos Vault del 07
    # usan el 8200) y un resto del anterior hace fallar al siguiente por una
    # razón que no tiene que ver con el ejercicio.
    echo "  limpiando el módulo antes de $lab..."
    limpiar_modulo
  fi

  grabar "$lab"; r=$?
  case "$r" in
    0) ok=$((ok + 1)) ;;
    2) saltados=$((saltados + 1)) ;;
    *) fallos=$((fallos + 1)) ;;
  esac
done

if [[ "$MANTENER" != "1" ]]; then
  echo
  echo "  limpieza final del módulo..."
  limpiar_modulo
fi

echo
echo "=== $MOD: $ok grabados, $fallos fallos, $saltados saltados ==="
[[ "$fallos" -eq 0 ]]
