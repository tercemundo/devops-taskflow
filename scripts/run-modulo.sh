#!/usr/bin/env bash
# ============================================================================
# Corre todos los labs de un módulo, de punta a punta, y reporta el resultado.
#
# Uso:
#   bash scripts/run-modulo.sh 05            # todos los labs del módulo
#   bash scripts/run-modulo.sh 05 03 07      # sólo esos labs
#   bash scripts/run-modulo.sh 05 --no-clean # sin limpiar el módulo antes
#   bash scripts/run-modulo.sh 08 --seq      # acumulativo: limpia una vez
#   bash scripts/run-modulo.sh 08 --keep     # deja el módulo montado al salir
#
# Para cada lab: genera el escenario, corre las respuestas y cuenta las
# verificaciones. La limpieza se hace AL PRINCIPIO y AL FINAL del módulo, no
# entre labs: los ejercicios son acumulativos (el 04 del 08 publica el Ingress
# del stack que desplegó el 03) y limpiar en el medio rompe esa cadena.
# Los módulos acumulativos (06, 08) corren así por defecto.
#
# Corré esto desde la raíz del repo. Es el mismo lazo que usa la validación
# del curso, así que un verde acá es un verde de verdad.
#
# OJO con la diferencia entre los dos tipos de módulo:
#   - Independientes (01-05, 07, 09): cada lab se limpia antes de correr,
#     porque comparten puertos o namespaces (los dos Vault del 07 usan el
#     8200) y un resto del anterior ensucia al siguiente.
#   - Acumulativos (06, 08): los labs se encadenan a propósito y se corren en
#     secuencia. Para limpiar el módulo entero, después, está
#     scripts/cleanup_total-mod.sh.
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
SEQ=0
NO_SEQ=0
NO_CLEAN_FINAL=0
SOLO=()
for arg in "$@"; do
  case "$arg" in
    --no-clean) LIMPIAR=0 ;;
    --keep) NO_CLEAN_FINAL=1 ;;
    --seq) SEQ=1 ;;
    --no-seq) NO_SEQ=1 ;;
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

# Módulos donde los labs se construyen uno sobre otro: el 06 (el 05 reutiliza
# el ArgoCD del 04) y el 08 (el 04 publica el Ingress del stack que desplegó
# el 03, y el 05 lo empaqueta en Helm). En estos, limpiar entre un lab y otro
# destruye justo lo que el siguiente necesita.
MODULOS_ACUMULATIVOS="06 08"

es_acumulativo() {
  local m="${1#0}"; m="0$m"
  case " $MODULOS_ACUMULATIVOS " in *" $m "*) return 0 ;; esac
  return 1
}

# Por defecto, los módulos acumulativos corren en secuencia; --no-seq lo
# desactiva (útil para depurar un lab suelto).
[[ "$SEQ" == "0" && "$NO_SEQ" == "0" ]] && es_acumulativo "$MOD" && SEQ=1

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

ok=0; fallos=0; total=0; primer_lab=1
echo "=== módulo $MOD ==="
[[ "$SEQ" == "1" ]] && echo "  (modo secuencial: los labs se encadenan, se limpia una vez al inicio)"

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

  # En modo secuencial (--seq) los labs se encadenan: el módulo se limpia una
  # sola vez, al principio, y cada lab construye sobre el anterior. Lo usan
  # los módulos acumulativos, como el 08 (03 despliega, 04 publica el Ingress,
  # 05 lo empaqueta en Helm): limpiar antes de cada uno destruye justo lo que
  # el anterior dejó listo.
  if [[ "$SEQ" == "1" ]]; then
    [[ "$primer_lab" == "1" ]] && { limpiar_modulo; primer_lab=0; }
    limpiar_uno "$MOD/cleanup/$lab.cleanup.sh"
  else
    [[ "$LIMPIAR" == "1" ]] && limpiar_modulo
    limpiar_uno "$MOD/cleanup/$lab.cleanup.sh"
  fi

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

# La limpieza va AL FINAL, no entre labs: los ejercicios de un módulo se
# apoyan en lo que dejó el anterior. Si se limpiara entre uno y otro, el
# siguiente arrancaría sin la base que espera. Después de validar el módulo
# completo sí se desarma todo, para dejar la máquina lista para el próximo.
if [[ "$LIMPIAR" == "1" && "$NO_CLEAN_FINAL" != "1" ]]; then
  echo
  echo "--- limpieza final del módulo $MOD ---"
  limpiar_modulo
  echo "--- módulo $MOD limpio ---"
fi

[[ "$fallos" -eq 0 ]]
