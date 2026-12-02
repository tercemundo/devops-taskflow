#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — CI/CD 06: Gitea Actions y supply chain
# Siempre offline: validador propio + actionlint si existe. NUNCA clona acciones,
# no ejecuta workflows, no instala herramientas y no consulta Gitea/GitHub.
# ============================================================================
set -euo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/06_cicd/06_lab_marketplace_actions_y_supply_chain.sh"
WORK_DIR="/tmp/lab-cicd-marketplace"
EXPECTED_WORK_DIR="/tmp/lab-cicd-marketplace"
WORKFLOW="$WORK_DIR/.gitea/workflows/supply-chain.yml"
VALIDATOR="$WORK_DIR/tools/validate_actions.py"
REQUIRE_ACTIONLINT="${REQUIRE_ACTIONLINT:-0}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
warn() { printf '    \033[33mAVISO:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] \
  || die "ruta de trabajo inesperada: $WORK_DIR"
[[ "$REQUIRE_ACTIONLINT" =~ ^[01]$ ]] || die "REQUIRE_ACTIONLINT sólo admite 0 o 1"
command -v python3 >/dev/null 2>&1 || die "python3 es requerido; no se instala automáticamente"

if [[ ! -f "$WORKFLOW" || ! -f "$VALIDATOR" || ! -f "$WORK_DIR/tests/test_validator.sh" ]]; then
  step "Escenario no encontrado: ejecutando el generador local"
  [[ -f "$SETUP" ]] || die "no existe el generador: $SETUP"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"
mkdir -p state
chmod 700 state

step "Paso 0 — sintaxis de scripts y validador sin dependencias externas"
bash -n "$SETUP"
bash -n tests/test_validator.sh
bash -n .gitea/actions/taskflow-audit/audit.sh
python3 - "$VALIDATOR" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text(encoding="utf-8")
compile(source, sys.argv[1], "exec")
print("    OK: sintaxis Python válida, sin generar __pycache__")
PY
ok "bash -n y compilación estática de Python completados"

step "Paso 1 — pruebas offline del validador propio"
bash tests/test_validator.sh
ok "SHA estricto para no oficiales, tags, allowlist y referencias locales verificados"

step "Paso 2 — descubrimiento predeterminado, sin clonar ni resolver acciones"
python3 tools/validate_actions.py --root "$WORK_DIR" --strict
ok "workflows y acciones locales revisados; el validador no usa red ni subprocess"

step "Paso 3 — actionlint compatible con Gitea Runner 5"
ACTIONLINT_OK=0
if command -v actionlint >/dev/null 2>&1; then
  # actionlint valida GitHub Actions y no reconoce el prefijo Gitea builtin:.
  # La excepción ignora SÓLO el formato de builtin:checkout; no esconde otros
  # uses, permisos, expresiones, metadatos de la acción local o errores YAML.
  actionlint -color=false \
    -ignore 'specifying action "builtin:checkout" in invalid format.*' \
    .gitea/workflows/supply-chain.yml
  ACTIONLINT_OK=1
  ok "actionlint validó YAML, expresiones, permisos y acción composite local"
elif [[ "$REQUIRE_ACTIONLINT" == "1" ]]; then
  die "REQUIRE_ACTIONLINT=1 pero actionlint no está en PATH; no se instala automáticamente"
else
  warn "actionlint no está en PATH: validación omitida; el validador Python sí se ejecutó"
fi

step "Paso 4 — comprobar la comparación checkout sin ejecutar ninguna variante"
grep -Fq 'uses: actions/checkout@v7' examples/checkout-comparativo.yml \
  || die "falta actions/checkout@v7 en el comparativo"
grep -Fq 'uses: builtin:checkout' examples/checkout-comparativo.yml \
  || die "falta builtin:checkout en el comparativo"
grep -Fq '"default_actions_url": "self"' supply-chain-policy.json \
  || die "la política debe documentar DEFAULT_ACTIONS_URL=self"
python3 tools/validate_actions.py --root "$WORK_DIR" \
  examples/checkout-comparativo.yml > state/checkout-comparativo.txt 2>&1
chmod 600 state/checkout-comparativo.txt
# Con self, actions/checkout es un mirror local no oficial y exige SHA en strict.
if python3 tools/validate_actions.py --root "$WORK_DIR" --strict \
  examples/checkout-comparativo.yml > state/checkout-estricto.txt 2>&1; then
  die "el comparativo con mirror/tag debía fallar en modo estricto"
fi
grep -Fq 'requiere SHA completo' state/checkout-estricto.txt \
  || die "el comparativo no falló por la regla de pinning esperada"
chmod 600 state/checkout-estricto.txt
ok "actions/checkout@v7 se distingue de builtin:checkout y de su resolución self"

step "Paso 5 — política de no descargas del workflow principal"
if grep -Eq '^[[:space:]]+uses:[[:space:]]+(actions/|https?://|self:|docker://)' "$WORKFLOW"; then
  die "el workflow principal contiene una referencia remota"
fi
if grep -En '^[[:space:]]*(curl|wget|git[[:space:]]+clone|docker[[:space:]]+pull)([[:space:]]|$)' \
  "$WORKFLOW" .gitea/actions/taskflow-audit/audit.sh; then
  die "los pasos ejecutables contienen una descarga"
fi
grep -Fq 'permissions:' "$WORKFLOW" || die "faltan permissions explícitas"
grep -Fq 'contents: read' "$WORKFLOW" || die "falta contents: read"
if grep -Eq '^[[:space:]]+[A-Za-z0-9_-]+:[[:space:]]+write[[:space:]]*$' "$WORKFLOW"; then
  die "el workflow principal solicita permisos write"
fi
ok "sólo builtin + acción local, contents:read y sin comandos de descarga"

step "Verificaciones finales"
[[ "$ACTIONLINT_OK" == "1" || "$REQUIRE_ACTIONLINT" == "0" ]] \
  || die "actionlint obligatorio no ejecutado"
echo "  - builtin:checkout: aceptado en runner5-dind; no portable a Runner 6."
echo "  - acción local: revisada en .gitea/actions, sin pin remoto ni descarga."
echo "  - actions/checkout@v7: tag remoto; con self exige mirror y SHA en strict."
echo "  - no se clonaron acciones ni se ejecutaron jobs o comandos git/network."
ok "TODAS LAS VERIFICACIONES OFFLINE PASARON"
