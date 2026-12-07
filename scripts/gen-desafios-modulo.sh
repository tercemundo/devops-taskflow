#!/usr/bin/env bash
# ============================================================================
# GEN-DESAFIOS-MODULO — Genera los PDF de desafíos de un módulo
# ============================================================================
#
# Uso:
#   bash scripts/gen-desafios-modulo.sh 01
#   bash scripts/gen-desafios-modulo.sh 01 02 03
#
# Genera <mod>/desafios/desafioN.pdf por cada <mod>/scripts/*.sh, donde N es
# el número del lab (01_lab_x.sh -> desafio1.pdf).
#
# Cada PDF sale de dos fuentes, ambas del repo:
#   <mod>/scripts/<lab>.sh   -> consigna y datos del escenario
#   <mod>/soluciones/<lab>.md -> solución paso a paso
#
# Requiere google-chrome (o chromium) para imprimir el HTML a PDF.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
cd "$ROOT"

GEN="$HERE/gen-desafio.py"
[[ -f "$GEN" ]] || { echo "ERROR: falta $GEN" >&2; exit 1; }

if ! command -v google-chrome >/dev/null 2>&1 && ! command -v chromium >/dev/null 2>&1; then
  echo "ERROR: hace falta google-chrome o chromium para generar los PDF" >&2
  exit 1
fi

if [[ $# -eq 0 ]]; then
  echo "Uso: bash scripts/gen-desafios-modulo.sh <modulo> [modulo...]" >&2
  echo "Ejemplo: bash scripts/gen-desafios-modulo.sh 01 02 03" >&2
  exit 1
fi

total=0
fallos=0

for mod in "$@"; do
  case "$mod" in
    [0-9][0-9]) ;;
    *) echo "ERROR: módulo inesperado: $mod (se espera 01, 02, ...)" >&2; exit 1 ;;
  esac

  [[ -d "$mod/scripts" ]] || { echo "ERROR: no existe $mod/scripts" >&2; exit 1; }

  echo "=== módulo $mod ==="
  mkdir -p "$mod/desafios"
  n=0; saltados=0
  for s in "$mod"/scripts/*.sh; do
    lab="$(basename "$s" .sh)"

    # Los .test.sh son pruebas internas del lab, no ejercicios.
    case "$lab" in *.test) continue ;; esac

    num="${lab%%_*}"      # "01" -> 1
    num="$((10#$num))"

    # Un setup (00_*) sin guía de solución no es un desafío para entregar.
    if [[ ! -f "$mod/soluciones/$lab.md" && ! -f "$mod/soluciones/$lab.answers.sh" ]]; then
      printf '    %-16s (omitido: %s no es un ejercicio)\n' "-" "$lab"
      saltados=$((saltados + 1)); continue
    fi

    out="$mod/desafios/desafio${num}.pdf"

    if python3 "$GEN" "$mod" "$lab" "$out" >/dev/null; then
      printf '    %-16s <- %s (%s)\n' "desafio${num}.pdf" "$lab" \
        "$(du -h "$out" | cut -f1)"
      n=$((n + 1)); total=$((total + 1))
    else
      echo "    FALLO: $lab" >&2
      fallos=$((fallos + 1))
    fi
  done
  echo "    ($n PDFs en $mod/desafios/; $saltados omitidos)"
done

echo
echo "=== total: $total PDFs, $fallos fallos ==="
[[ $fallos -eq 0 ]]
