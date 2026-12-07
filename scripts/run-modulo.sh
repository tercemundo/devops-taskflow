#!/usr/bin/env bash
# ============================================================================
# Corre todos los labs de un módulo, de punta a punta, y reporta el resultado.
#
# Uso:
#   bash scripts/run-modulo.sh 05            # todos los labs del módulo
#   bash scripts/run-modulo.sh 05 03 07      # sólo esos labs
#   bash scripts/run-modulo.sh 05 --no-clean # sin limpiar el módulo antes
#
# Para cada lab: limpia el módulo, genera el escenario, corre las respuestas
# y cuenta las verificaciones. La limpieza previa de TODO el módulo (no sólo
# del lab) es lo que garantiza el aislamiento: varios labs comparten puertos
# (los dos Vault del 07 usan el 8200) o namespaces, y un resto del lab
# anterior hace fallar al siguiente por una razón que no tiene que ver con
# el ejercicio.
#
# Corré esto desde la raíz del repo. Es el mismo lazo que usa la validación
# del curso, así que un verde acá es un verde de verdad.
# ============================================================================
set -uo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 1

MOD="${1:-}"
[[ -n "$MOD" ]] || {
  echo "Uso: bash scripts/run-modulo.sh <modulo> [labs...] [--no-clean]" >&2
  echo "  módulos: $(ls -d [0-9][0-9] 2>/dev/null | tr '\n' ' ')" >&2
  exit 2
}
shift

[[ -d "$MOD/scripts" ]] || {
  echo "ERROR: no existe $MOD/scripts" >&2
  exit 1
}

LIMPIAR=1
SOLO=()
for arg in "$@"; do
  case "$arg" in
    --no-clean) LIMPIAR=0 ;;
    *) SOLO+=("$arg") ;;
  esac
done

# Ansible aborta si hereda un locale que la máquina no tiene generado (pasa
# cuando el cliente SSH reenvía LC_* propios, por ejemplo es_AR en un Debian
# con sólo en_US). Se fija uno que siempre existe.
export LC_ALL=C.UTF-8 LANG=C.UTF-8
unset LC_NUMERIC LC_TIME LC_MONETARY LC_PAPER LC_NAME LC_ADDRESS \
      LC_TELEPHONE LC_MEASUREMENT LC_IDENTIFICATION LC_CTYPE LC_COLLATE 2>/dev/null

# Los cleanups y las respuestas exigen kubectl/helm/k3d/terraform en el PATH.
# En un shell no interactivo (por ejemplo por SSH sin -l) esas rutas no
# siempre están cargadas: se agregan las habituales antes de arrancar.
for dir in /usr/local/bin "$HOME/devops-taskflow-tools/bin" "$HOME/.local/bin"; do
  [[ -d "$dir" ]] && case ":$PATH:" in *":$dir:"*) ;; *) PATH="$dir:$PATH" ;; esac
done
export PATH

limpiar_modulo() {
  local c
  for c in "$MOD"/cleanup/*.cleanup.sh; do
    [[ -f "$c" ]] || continue
    limpiar_uno "$c"
  done
}

# Los cleanups de 04 en adelante se niegan a borrar sin un token explícito:
# piden confirmación porque borran namespaces, releases de Helm, volúmenes o
# el stack de Gitea. Eso está bien y no se toca. Lo que hace este runner es
# leer la instrucción que el propio cleanup imprime ("Volvé a correr con
# VAR=token bash ...") y re-ejecutarlo con esa variable. Así el token sigue
# viviendo en un solo lugar: el cleanup.
limpiar_uno() {
  local c="$1" out linea
  out="$(bash "$c" 2>&1)" || true

  # El cleanup pide confirmación: buscar "VAR=token" en lo que imprimió.
  linea="$(grep -oE '[A-Z_]+_CLEANUP_CONFIRM=[A-Za-z0-9_-]+' <<<"$out" | head -1)"
  if [[ -n "$linea" ]]; then
    env "$linea" bash "$c" >/dev/null 2>&1 || true
  fi
}

ok=0; fallos=0; total=0
echo "=== módulo $MOD ==="

for s in "$MOD"/scripts/*.sh; do
  [[ -f "$s" ]] || continue
  lab="$(basename "$s" .sh)"
  case "$lab" in *.test) continue ;; esac

  # Filtro opcional por número o por nombre.
  if [[ ${#SOLO[@]} -gt 0 ]]; then
    elegido=0
    for sel in "${SOLO[@]}"; do
      case "$lab" in
        "$sel"|"$sel"_*|"$sel"*) elegido=1; break ;;
      esac
    done
    [[ "$elegido" == "1" ]] || continue
  fi

  [[ "$LIMPIAR" == "1" ]] && limpiar_modulo
  limpiar_uno "$MOD/cleanup/$lab.cleanup.sh"

  log="$(mktemp "${TMPDIR:-/tmp}/run-modulo-XXXXXX")"
  bash "$s" >/dev/null 2>&1
  bash "$MOD/soluciones/$lab.answers.sh" >"$log" 2>&1
  rc=$?

  n="$(grep -c 'OK:' "$log" 2>/dev/null || true)"
  total=$((total + n))
  if [[ "$rc" -eq 0 ]]; then
    ok=$((ok + 1))
    printf '  OK    %-52s %s verificaciones\n' "$lab" "$n"
  else
    fallos=$((fallos + 1))
    printf '  FALLA %-52s %s OK\n' "$lab" "$n"
    grep -E 'FALLA:|ERROR:' "$log" 2>/dev/null | head -3 | sed 's/^/        /'
  fi
  rm -f "$log"
done

echo "=== $MOD: $ok labs ok, $fallos fallos, $total verificaciones ==="
[[ "$fallos" -eq 0 ]]
