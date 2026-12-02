#!/usr/bin/env bash
# ============================================================================
# LAB 06 — Gitea Actions, Marketplace y supply chain
# Genera un workflow sin descargas externas y un validador offline de referencias.
# No clona acciones, no ejecuta jobs, no instala herramientas ni publica nada.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-marketplace"
EXPECTED_WORK_DIR="/tmp/lab-cicd-marketplace"
MARKER_NAME=".taskflow-lab-owner"
MARKER_VALUE="taskflow-lab06-supply-chain-v1"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada; no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
if [[ -L "$WORK_DIR" || ( -e "$WORK_DIR" && ! -d "$WORK_DIR" ) ]]; then
  die "la ruta existe y no es un directorio regular: $WORK_DIR"
fi
if [[ -d "$WORK_DIR" ]]; then
  [[ -O "$WORK_DIR" ]] || die "el directorio no pertenece al usuario actual: $WORK_DIR"
  if [[ -f "$WORK_DIR/$MARKER_NAME" ]]; then
    grep -Fxq "$MARKER_VALUE" "$WORK_DIR/$MARKER_NAME" \
      || die "la marca de propiedad no coincide; se preserva $WORK_DIR"
    rm -rf -- "$WORK_DIR"
  elif [[ -n "$(find "$WORK_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    die "el directorio no está vacío y no tiene marca del lab; se preserva $WORK_DIR"
  fi
fi

umask 077
mkdir -p \
  "$WORK_DIR/.gitea/workflows" \
  "$WORK_DIR/.gitea/actions/taskflow-audit" \
  "$WORK_DIR/tools" "$WORK_DIR/examples" "$WORK_DIR/tests" "$WORK_DIR/state"
printf '%s\n' "$MARKER_VALUE" > "$WORK_DIR/$MARKER_NAME"
chmod 700 "$WORK_DIR" "$WORK_DIR/state"
cd "$WORK_DIR"

cat <<'EOF' > .gitea/workflows/supply-chain.yml
name: TaskFlow Lab 06 - Supply chain local

on:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: taskflow-lab06-${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: false

jobs:
  auditoria:
    name: Auditoría local sin descargas de acciones
    # Label atendido por runner5-dind en taskflow-gitea-actions-net.
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: Checkout integrado de Runner 5
        uses: builtin:checkout

      - name: Ejecutar acción composite local y revisada
        uses: ./.gitea/actions/taskflow-audit

      - name: Verificación final de permisos y referencias
        shell: bash
        run: |
          set -euo pipefail
          python3 tools/validate_actions.py \
            --root "$GITHUB_WORKSPACE" \
            --strict \
            .gitea/workflows/supply-chain.yml
          printf 'Supply chain validado sin Marketplace ni descargas externas.\n'
EOF

cat <<'EOF' > .gitea/actions/taskflow-audit/action.yml
name: TaskFlow supply-chain audit
description: Valida referencias y pinning con archivos locales, sin red ni Node.
runs:
  using: composite
  steps:
    - name: Ejecutar validador Python local
      shell: bash
      env:
        TASKFLOW_ACTION_ROOT: ${{ github.action_path }}
      run: |
        set -euo pipefail
        bash "$TASKFLOW_ACTION_ROOT/audit.sh"
EOF

cat <<'EOF' > .gitea/actions/taskflow-audit/audit.sh
#!/usr/bin/env bash
# Acción local deliberadamente pequeña: no curl, wget, git clone ni instalación.
set -euo pipefail

ROOT="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE es requerido}"
[[ -f "$ROOT/tools/validate_actions.py" ]] || {
  echo "ERROR: falta tools/validate_actions.py en el workspace" >&2
  exit 1
}
python3 "$ROOT/tools/validate_actions.py" \
  --root "$ROOT" \
  --strict \
  "$ROOT/.gitea/workflows/supply-chain.yml"
printf 'Acción local completada: referencias revisadas sin acceso a la red.\n'
EOF
chmod +x .gitea/actions/taskflow-audit/audit.sh

cat <<'EOF' > .actionlint.yml
# actionlint no conoce el runner local; declarar su label evita un falso positivo.
self-hosted-runner:
  labels:
    - gitea:3000
EOF

cat <<'EOF' > supply-chain-policy.json
{
  "schema_version": 1,
  "default_actions_url": "self",
  "allowed_hosts": [
    "github.com",
    "localhost:3000",
    "gitea:3000"
  ],
  "local_http_hostnames": [
    "localhost",
    "127.0.0.1",
    "gitea"
  ],
  "allowed_owners": [
    "actions",
    "github",
    "taskflow-labs"
  ],
  "official_owners": [
    "actions",
    "github"
  ],
  "official_hosts": [
    "github.com"
  ],
  "allowed_builtins": [
    "checkout"
  ],
  "allow_docker": false
}
EOF

cat <<'EOF' > tools/validate_actions.py
#!/usr/bin/env python3
"""Validador offline de referencias ``uses:`` y permisos básicos.

No es un parser YAML completo ni reemplaza actionlint: localiza referencias en
archivos controlados y aplica allowlist/pinning. Nunca clona, descarga, resuelve
DNS ni ejecuta acciones. Sólo usa la biblioteca estándar de Python.
"""

import argparse
import json
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

USES_RE = re.compile(r"^\s*(?:-\s+)?uses:\s*(?P<value>.+?)\s*$")
SHA_RE = re.compile(r"^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})$")
OWNER_RE = re.compile(r"^[A-Za-z0-9_.-]+$")


class Report:
    def __init__(self):
        self.errors = []
        self.warnings = []
        self.checked = 0

    def error(self, path, line, message):
        self.errors.append(f"{path}:{line}: ERROR: {message}")

    def warning(self, path, line, message):
        self.warnings.append(f"{path}:{line}: AVISO: {message}")


def scalar(text):
    """Lee el escalar simple permitido para uses; no evalúa YAML arbitrario."""
    value = text.strip()
    if not value:
        raise ValueError("uses vacío")
    if value.startswith(("|", ">")):
        raise ValueError("uses multilínea no admitido por el validador de referencias")
    if value.startswith('"'):
        try:
            parsed = json.loads(value)
        except json.JSONDecodeError as exc:
            raise ValueError("string JSON/YAML doble inválida") from exc
        if not isinstance(parsed, str):
            raise ValueError("uses debe ser texto")
        return parsed
    if value.startswith("'"):
        if len(value) < 2 or not value.endswith("'"):
            raise ValueError("string simple sin cierre")
        return value[1:-1].replace("''", "'")
    return re.split(r"\s+#", value, maxsplit=1)[0].strip()


def contained_file(root, candidate):
    resolved_root = root.resolve()
    resolved = candidate.resolve()
    try:
        resolved.relative_to(resolved_root)
    except ValueError as exc:
        raise ValueError(f"ruta fuera del root: {candidate}") from exc
    if not resolved.is_file():
        raise ValueError(f"archivo inexistente: {candidate}")
    return resolved


def remote_parts(base):
    parts = [part for part in base.split("/") if part]
    if len(parts) < 2 or any(part in {".", ".."} for part in parts):
        raise ValueError("se esperaba owner/repo[/path]")
    owner, repo = parts[0], parts[1]
    if not OWNER_RE.fullmatch(owner) or not repo or repo in {".", ".."}:
        raise ValueError("owner/repo inválido")
    return owner, repo


def split_remote(spec):
    if "${{" in spec or "}}" in spec:
        raise ValueError("referencias dinámicas no admitidas por la política")
    base, separator, ref = spec.rpartition("@")
    if not separator or not base or not ref:
        raise ValueError("acción remota sin @ref completo")
    if any(char.isspace() for char in ref):
        raise ValueError("ref contiene espacios")
    return base, ref


def check_remote(report, path, line, spec, source, host, official, policy, strict, owner_override=None):
    base, ref = split_remote(spec)
    owner = owner_override if owner_override is not None else remote_parts(base)[0]
    if owner not in policy["allowed_owners"]:
        report.error(path, line, f"owner fuera de allowlist: {owner}")
        return
    pinned = bool(SHA_RE.fullmatch(ref))
    if strict and not official and not pinned:
        report.error(
            path,
            line,
            f"acción no oficial ({source}) requiere SHA completo de 40/64 hex; ref={ref!r}",
        )
        return
    if not pinned:
        if official:
            report.warning(path, line, f"tag/rama oficial permitido por política; SHA recomendado: {spec}")
        else:
            report.warning(path, line, f"tag/rama no oficial mutable: {spec}; usá --strict para exigir SHA")
    if official and host not in policy["official_hosts"]:
        report.error(path, line, f"owner oficial declarado en host no oficial: {host}")
        return
    report.checked += 1
    print(f"  OK {source}: {spec}")


def check_reference(report, path, line, spec, root, policy, strict):
    if spec.startswith("./"):
        if "@" in spec or "${{" in spec:
            report.error(path, line, "acción local con @ref o expresión no admitida")
            return
        try:
            action_dir = (root / spec).resolve()
            actions_root = (root / ".gitea/actions").resolve()
            action_dir.relative_to(actions_root)
            metadata = [candidate for candidate in (action_dir / "action.yml", action_dir / "action.yaml")
                        if candidate.is_file()]
            if len(metadata) != 1:
                raise ValueError("debe existir exactamente un action.yml/action.yaml local")
        except ValueError as exc:
            report.error(path, line, f"acción local inválida: {exc}")
            return
        report.checked += 1
        print(f"  OK local (sin pin ni descarga): {spec}")
        return

    if spec.startswith("builtin:"):
        name = spec.removeprefix("builtin:")
        if name not in policy["allowed_builtins"]:
            report.error(path, line, f"builtin fuera de allowlist: {name}")
            return
        report.checked += 1
        print(f"  OK builtin Runner 5 (sin descarga): {spec}")
        return

    if spec.startswith("docker://"):
        if not policy["allow_docker"]:
            report.error(path, line, "acciones docker:// deshabilitadas por la política offline")
            return
        if not re.search(r"@sha256:[0-9a-fA-F]{64}$", spec):
            report.error(path, line, "imagen Docker sin digest sha256 completo")
            return
        report.checked += 1
        print(f"  OK docker con digest: {spec}")
        return

    if spec.startswith(("https://", "http://")):
        try:
            base, ref = split_remote(spec)
            parsed = urlsplit(base)
            if parsed.username or parsed.password or parsed.query or parsed.fragment:
                raise ValueError("credenciales, query y fragment no admitidos")
            host = parsed.netloc
            if host not in policy["allowed_hosts"]:
                raise ValueError(f"host fuera de allowlist: {host}")
            if parsed.scheme == "http" and parsed.hostname not in policy["local_http_hostnames"]:
                raise ValueError("HTTP sólo se permite para hosts locales explícitos")
            owner, _ = remote_parts(parsed.path.strip("/"))
            official = owner in policy["official_owners"] and host in policy["official_hosts"]
            # Reconstruir conserva owner/repo/path y ref, sin componentes prohibidos.
            normalized = f"{parsed.scheme}://{host}/{parsed.path.strip('/')}@{ref}"
            check_remote(
                report, path, line, normalized, "URL absoluta", host,
                official, policy, strict, owner_override=owner,
            )
        except ValueError as exc:
            report.error(path, line, f"URL absoluta inválida: {exc}")
        return

    if spec.startswith("self:"):
        try:
            base, ref = split_remote(spec)
            relative = base.removeprefix("self:")
            owner, _ = remote_parts(relative)
            normalized = f"self:{relative}@{ref}"
            check_remote(
                report, path, line, normalized, "self", "self",
                False, policy, strict, owner_override=owner,
            )
        except ValueError as exc:
            report.error(path, line, f"referencia self inválida: {exc}")
        return

    try:
        base, ref = split_remote(spec)
        owner, _ = remote_parts(base)
        default_source = policy["default_actions_url"]
        if default_source not in {"self", "github"}:
            raise ValueError("default_actions_url debe ser self o github")
        host = "github.com" if default_source == "github" else "self"
        official = default_source == "github" and owner in policy["official_owners"]
        normalized = f"{base}@{ref}"
        source = "relativa=>github.com" if default_source == "github" else "relativa=>self"
        check_remote(report, path, line, normalized, source, host, official, policy, strict)
    except ValueError as exc:
        report.error(path, line, f"referencia remota inválida: {exc}")


def check_permissions(report, path, text, strict):
    lines = text.splitlines()
    found = False
    for index, line in enumerate(lines):
        match = re.match(r"^(\s*)permissions:\s*([^#]*)", line)
        if not match:
            continue
        found = True
        indent = len(match.group(1))
        value = match.group(2).strip()
        if value in {"write", "write-all"}:
            report.error(path, index + 1, "permissions de escritura no admitidas")
        if not value:
            for child_index in range(index + 1, len(lines)):
                child = lines[child_index]
                if child.strip() and len(child) - len(child.lstrip()) <= indent:
                    break
                if re.search(r":\s*write\s*(?:#.*)?$", child):
                    report.error(path, child_index + 1, "scope Actions con write no admitido")
    if strict and not found:
        report.error(path, 1, "workflow sin permissions explícitas en modo estricto")


def validate_file(report, path, root, policy, strict):
    text = path.read_text(encoding="utf-8")
    relative = path.relative_to(root)
    for number, line in enumerate(text.splitlines(), 1):
        match = USES_RE.match(line)
        if not match:
            continue
        try:
            reference = scalar(match.group("value"))
        except ValueError as exc:
            report.error(relative, number, str(exc))
            continue
        check_reference(report, relative, number, reference, root, policy, strict)
    if str(relative).startswith(".gitea/workflows/"):
        check_permissions(report, relative, text, strict)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="*", help="YAML a revisar; default: workflows y acciones locales")
    parser.add_argument("--root", default=".", help="raíz del escenario/repo")
    parser.add_argument("--policy", help="JSON de política; default: ROOT/supply-chain-policy.json")
    parser.add_argument("--strict", action="store_true", help="exige SHA completo para acciones no oficiales")
    args = parser.parse_args()

    root = Path(args.root).resolve()
    if not root.is_dir():
        parser.error(f"root inexistente: {root}")
    policy_path = Path(args.policy) if args.policy else root / "supply-chain-policy.json"
    try:
        policy_path = contained_file(root, policy_path)
        with policy_path.open(encoding="utf-8") as stream:
            policy = json.load(stream)
        required = {
            "default_actions_url", "allowed_hosts", "local_http_hostnames",
            "allowed_owners", "official_owners", "official_hosts",
            "allowed_builtins", "allow_docker",
        }
        if policy.get("schema_version") != 1 or not required.issubset(policy):
            raise ValueError("schema o claves de política inválidos")
        for key in required - {"default_actions_url", "allow_docker"}:
            if not isinstance(policy[key], list):
                raise ValueError(f"la política {key} debe ser lista")
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        parser.error(f"política inválida: {exc}")

    try:
        if args.files:
            paths = []
            for raw in args.files:
                candidate = Path(raw)
                if not candidate.is_absolute():
                    candidate = root / candidate
                paths.append(contained_file(root, candidate))
        else:
            paths = sorted((root / ".gitea/workflows").glob("*.y*ml"))
            paths += sorted((root / ".gitea/actions").glob("*/action.y*ml"))
            paths = [contained_file(root, path) for path in paths]
        if not paths:
            raise ValueError("no hay archivos YAML para validar")
    except ValueError as exc:
        parser.error(str(exc))

    report = Report()
    for path in paths:
        validate_file(report, path, root, policy, args.strict)
    for warning in report.warnings:
        print(warning, file=sys.stderr)
    for error in report.errors:
        print(error, file=sys.stderr)
    if report.errors:
        print(f"FALLA: {len(report.errors)} error(es); {report.checked} referencia(s) aceptada(s)", file=sys.stderr)
        return 1
    print(f"OK: {report.checked} referencia(s) revisada(s); strict={str(args.strict).lower()}; red=no")
    return 0


if __name__ == "__main__":
    sys.exit(main())
EOF
chmod +x tools/validate_actions.py

cat <<'EOF' > examples/checkout-comparativo.yml
# FRAGMENTO DE REFERENCIA: no está en .gitea/workflows y no se ejecuta.
# Con DEFAULT_ACTIONS_URL=self, la primera referencia exige un mirror local
# actions/checkout; en modo estricto ese mirror no oficial necesita SHA completo.
steps:
  - name: Checkout remoto, tag oficial sólo si la fuente real es github.com
    uses: actions/checkout@v7

  - name: Checkout integrado de Gitea Runner 5, sin descargar acción
    uses: builtin:checkout
EOF

cat <<'EOF' > examples/checkout-absoluto-oficial.yml
# Referencia absoluta: actions es oficial sólo porque el host real es github.com.
# El tag se admite como excepción de política, pero un SHA ofrece mejor pinning.
steps:
  - uses: https://github.com/actions/checkout@v7
EOF

cat <<'EOF' > examples/absoluta-local-sha.yml
# URL local ficticia: valida formato/allowlist, nunca abre la URL.
steps:
  - uses: http://localhost:3000/taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
EOF

cat <<'EOF' > examples/self-no-oficial-sha.yml
# Prefijo self: equivalente a un repo de la propia instancia, con SHA completo.
steps:
  - uses: self:taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
EOF

cat <<'EOF' > examples/no-oficial-tag.yml
# FALLA ESPERADA con --strict: v1 es un tag, no un SHA de commit.
steps:
  - uses: taskflow-labs/audit-demo@v1
EOF

cat <<'EOF' > examples/no-oficial-sha.yml
# Format válido para el ejercicio; el validador NO consulta si este repo existe.
steps:
  - uses: taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
EOF

cat <<'EOF' > examples/owner-no-permitido.yml
# FALLA ESPERADA incluso con SHA: el owner no está en la allowlist.
steps:
  - uses: tercero-desconocido/audit-demo@0123456789abcdef0123456789abcdef01234567
EOF

cat <<'EOF' > tests/test_validator.sh
#!/usr/bin/env bash
# Tests offline del validador propio; no clonan ni ejecutan acciones.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
REPORT_DIR="$ROOT/state/tests"
mkdir -p "$REPORT_DIR"
chmod 700 "$ROOT/state" "$REPORT_DIR"

bash -n "$ROOT/.gitea/actions/taskflow-audit/audit.sh"
python3 "$ROOT/tools/validate_actions.py" --root "$ROOT" --strict \
  .gitea/workflows/supply-chain.yml
python3 "$ROOT/tools/validate_actions.py" --root "$ROOT" --strict \
  examples/no-oficial-sha.yml \
  examples/checkout-absoluto-oficial.yml \
  examples/absoluta-local-sha.yml \
  examples/self-no-oficial-sha.yml
python3 "$ROOT/tools/validate_actions.py" --root "$ROOT" \
  examples/checkout-comparativo.yml > "$REPORT_DIR/comparativo.out" 2>&1
python3 "$ROOT/tools/validate_actions.py" --root "$ROOT" \
  examples/no-oficial-tag.yml > "$REPORT_DIR/tag-no-estricto.out" 2>&1

if python3 "$ROOT/tools/validate_actions.py" --root "$ROOT" --strict \
  examples/no-oficial-tag.yml > "$REPORT_DIR/tag-estricto.out" 2>&1; then
  echo "FALLA: el tag no oficial fue aceptado en modo estricto" >&2
  exit 1
fi
grep -Fq 'requiere SHA completo' "$REPORT_DIR/tag-estricto.out"

if python3 "$ROOT/tools/validate_actions.py" --root "$ROOT" --strict \
  examples/owner-no-permitido.yml > "$REPORT_DIR/owner.out" 2>&1; then
  echo "FALLA: un owner fuera de allowlist fue aceptado" >&2
  exit 1
fi
grep -Fq 'owner fuera de allowlist' "$REPORT_DIR/owner.out"

WORKFLOW="$ROOT/.gitea/workflows/supply-chain.yml"
grep -Fq 'uses: builtin:checkout' "$WORKFLOW"
grep -Fq 'uses: ./.gitea/actions/taskflow-audit' "$WORKFLOW"
grep -Fq 'runs-on: ubuntu-latest' "$WORKFLOW"
grep -Fq 'contents: read' "$WORKFLOW"
if grep -Eq '^[[:space:]]+uses:[[:space:]]+(actions/|https?://|self:|docker://)' "$WORKFLOW"; then
  echo "FALLA: el workflow principal depende de una descarga externa" >&2
  exit 1
fi
if grep -En '^[[:space:]]*(curl|wget|git[[:space:]]+clone|docker[[:space:]]+pull)([[:space:]]|$)' \
  "$WORKFLOW" "$ROOT/.gitea/actions/taskflow-audit/audit.sh"; then
  echo "FALLA: se detectó una descarga en los pasos ejecutables" >&2
  exit 1
fi
printf 'OK: workflow, allowlist, SHA estricto, tags y acción local verificados offline.\n'
EOF
chmod +x tests/test_validator.sh

cat <<'EOF' > .gitignore
state/
*.log
__pycache__/
EOF

cat <<'EOF' > LEEME.txt
LAB 06 — Gitea Actions, Marketplace y supply chain

El workflow principal usa únicamente builtin:checkout y una acción composite
local en .gitea/actions. No descarga acciones, imágenes ni herramientas.

Pruebas offline:
  bash tests/test_validator.sh
  python3 tools/validate_actions.py --root . --strict

actionlint (si existe) necesita una excepción acotada para builtin:checkout;
la respuesta documenta y ejecuta esa validación sin instalar nada.

No se clona ninguna acción. Los ejemplos con SHA son ficticios y sólo se valida
su formato, propietario y política. Cleanup: sólo /tmp/lab-cicd-marketplace.
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Gitea/GitHub Actions, Marketplace y supply chain):"
echo "1. Compará builtin:checkout, acciones locales, absolutas y DEFAULT_ACTIONS_URL=self."
echo "2. Revisá tags vs SHA, allowlist y permissions: contents: read."
echo "3. Ejecutá el validador propio en modo estricto; no clona acciones."
echo "4. La respuesta añade actionlint si está disponible, con excepción sólo para builtin."
echo "5. Compará actions/checkout@v7 con builtin:checkout y justificá cuándo aceptar cada uno."
echo "Respuesta: soluciones/06_cicd/06_lab_marketplace_actions_y_supply_chain.answers.sh"
echo "Limpieza: cleanup/06_cicd/06_lab_marketplace_actions_y_supply_chain.cleanup.sh"
echo "NO se ejecutó el workflow, no hubo red, descargas, instalación ni git mutations."
echo "================================================================="
