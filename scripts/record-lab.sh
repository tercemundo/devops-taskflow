#!/usr/bin/env bash
# ============================================================================
# RECORD-LAB — Graba el ascii-cinema (.cast) de un ejercicio del curso
# ============================================================================
#
# Uso:
#   bash scripts/record-lab.sh 01 07_setup_conflictos_rebase
#   bash scripts/record-lab.sh 03 06_lab_requests_limits_y_qos
#   bash scripts/record-lab.sh 02/unidad-01 01_instalar_docker_y_compose
#
# Qué hace, en orden:
#   1. Corre el cleanup del ejercicio (para partir de cero).
#   2. Corre el setup, que genera el escenario.
#   3. Graba el answers con asciinema y lo guarda en
#      <modulo>/soluciones/<lab>.cast
#   4. Reescribe los tiempos del cast para que se pueda leer: los labs corren
#      en décimas de segundo y sin esto la reproducción es instantánea.
#
# REQUISITOS
#   asciinema en ~/devops-taskflow-tools/venvs/asciinema (lo crea el setup).
#   El escenario se rehace desde cero: no uses esto si tenés trabajo sin guardar
#   en el directorio del lab.
#
# NOTA SOBRE SEGURIDAD
#   El cast contiene TODO lo que el ejercicio imprime, incluidos los valores de
#   ejemplo. Los labs de este curso usan credenciales ficticias (rootsecret,
#   cambiame), nunca credenciales reales. Si adaptás un ejercicio que use un
#   secreto de verdad, no lo grabes.
# ============================================================================
set -euo pipefail

MOD="${1:?falta el modulo (por ejemplo 01)}"
LAB="${2:?falta el nombre del lab (sin .sh)}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
cd "$ROOT"

if [[ ! "$MOD" =~ ^[0-9]{2}(/[A-Za-z0-9_-]+)?$ ]]; then
  echo "ERROR: usá un módulo (02) o una unidad de un nivel (02/unidad-01): $MOD" >&2
  exit 1
fi
case "$LAB" in
  [0-9][0-9]_*) ;;
  *) echo "ERROR: nombre de lab inesperado: $LAB" >&2; exit 1 ;;
esac

SCRIPT="$MOD/scripts/$LAB.sh"
ANSWERS="$MOD/soluciones/$LAB.answers.sh"
CLEANUP="$MOD/cleanup/$LAB.cleanup.sh"
CAST="$MOD/soluciones/$LAB.cast"

for f in "$SCRIPT" "$ANSWERS" "$CLEANUP"; do
  [[ -f "$f" ]] || { echo "ERROR: falta $f" >&2; exit 1; }
done

ASCIINEMA="${ASCIINEMA:-$HOME/devops-taskflow-tools/venvs/asciinema/bin/asciinema}"
if [[ ! -x "$ASCIINEMA" ]]; then
  echo "ERROR: no encuentro asciinema en $ASCIINEMA" >&2
  echo "       Creá el venv con: python3 -m venv ~/devops-taskflow-tools/venvs/asciinema" >&2
  echo "       y después:        ~/devops-taskflow-tools/venvs/asciinema/bin/pip install asciinema" >&2
  exit 1
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

step "1/3 Limpieza previa"
# "si" por stdin: los cleanups nuevos del curso piden confirmación antes de
# destruir (lab 08). Los que no la piden simplemente ignoran el stdin.
echo "si" | bash "$CLEANUP" >/dev/null 2>&1 || true
echo "    escenario limpio"

step "2/3 Generando el escenario"
bash "$SCRIPT" >/dev/null 2>&1
echo "    listo"

step "3/3 Grabando la solución"
export TERM=xterm-256color
export GIT_PAGER=cat PAGER=cat SYSTEMD_PAGER=cat GIT_TERMINAL_PROMPT=0

"$ASCIINEMA" rec \
  --overwrite \
  --quiet \
  --title "TaskFlow - $MOD/$LAB" \
  --cols 100 --rows 32 \
  --idle-time-limit 2 \
  --command "bash '$ANSWERS'" \
  "$CAST" >/dev/null 2>&1 || true

if [[ ! -f "$CAST" ]]; then
  echo "ERROR: asciinema no generó $CAST" >&2
  exit 1
fi

# Ritmo de lectura: 8 ms por carácter visible, con tope de 0,6 s por bloque.
python3 - "$CAST" <<'PY'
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
print(f"    {path} | {len(salida) - 1} eventos | {t:.1f}s de reproducción")
PY

echo
echo "Listo. Reproducilo con:"
echo "  $ASCIINEMA play $CAST"
