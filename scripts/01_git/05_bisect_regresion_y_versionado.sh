#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-git-bisect"
REPO="$WORK_DIR/taskflow-calc"

rm -rf "$WORK_DIR"
mkdir -p "$REPO"
cd "$REPO"

git init -b main
git config user.name "Alumno DevOps"
git config user.email "alumno@taskflow.local"

cat << 'EOF' > calc.py
"""Operaciones basicas de TaskFlow."""


def add(a, b):
    return a + b


def sub(a, b):
    return a - b
EOF

cat << 'EOF' > run_tests.sh
#!/usr/bin/env bash
set -euo pipefail
python3 - <<'PY'
import calc
assert calc.add(2, 3) == 5, f"add fallo: {calc.add(2,3)}"
assert calc.sub(10, 4) == 6, f"sub fallo: {calc.sub(10,4)}"
assert calc.mul(3, 4) == 12, f"mul fallo: {calc.mul(3,4)}"
assert abs(calc.mul(3.5, 4) - 14) < 1e-9, f"mul decimal fallo: {calc.mul(3.5,4)}"
print("TESTS OK")
PY
EOF
chmod +x run_tests.sh

cat << 'EOF' > README.md
# taskflow-calc
EOF

cat << 'EOF' > .gitignore
__pycache__/
*.pyc
EOF

git add .
git commit -m "feat: add y sub"
# 'mul' todavía no existe: este primer run se espera que falle
./run_tests.sh >/dev/null 2>&1 || echo "(esperado: los tests fallan porque mul aún no existe)"

cat << 'EOF' >> README.md
Pruebas unitarias basicas.
EOF
git commit -am "docs: README"

cat << 'EOF' > calc.py
"""Operaciones basicas de TaskFlow."""


def add(a, b):
    return a + b


def sub(a, b):
    return a - b


def mul(a, b):
    return a * b
EOF
git commit -am "feat: agregar mul"
./run_tests.sh >/dev/null

# --- COMMIT QUE ROMPE LOS TESTS (el culpable) ---
cat << 'EOF' > calc.py
"""Operaciones basicas de TaskFlow."""


def add(a, b):
    return a + b


def sub(a, b):
    return a - b


def mul(a, b):
    # MAL: "optimizacion" que trunca y rompe las multiplicaciones con decimales
    return int(a) * int(b)
EOF
git commit -am "perf: acelerar mul castando a enteros"

cat << 'EOF' >> README.md
Version 1.1 en desarrollo.
EOF
git commit -am "chore: actualizar README"

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $REPO"
echo "CONSIGNA (git bisect para localizar una regresion + versionado con tags):"
echo "1. Comprueba que los tests fallan en HEAD (exit code 1):"
echo "   ./run_tests.sh   # -> AssertionError: mul decimal fallo: 12"
echo "2. Localiza el commit culpable sin releer 50 commits a mano. Necesitas un commit BUENO:"
echo "   GOOD=\$(git rev-list --reverse HEAD | sed -n 3p)   # el 3ro: 'feat: agregar mul'"
echo "   git bisect start HEAD \$GOOD"
echo "   git bisect run ./run_tests.sh"
echo "   -> Git va marcando commits como good/bad y termina con:"
echo "      <sha> is the first bad commit"
echo "3. Inspeccioná esa revision y volvé:"
echo "   git bisect view"
echo "   git bisect reset"
echo "4. Arregla el bug en main y commiteá con convención:"
echo "   sed -i 's/return int(a) \\* int(b)/return a * b/' calc.py"
echo "   git commit -am 'fix(calc): eliminar truncamiento en mul'"
echo "   ./run_tests.sh   # -> TESTS OK"
echo "5. Versioná con tag ANOTADO (semver):"
echo "   git tag -a v1.1.0 -m 'v1.1.0: fix de mul y soporte de multiplicacion'"
echo "   git tag -n"
echo "   git describe --tags"
echo "   git log --oneline --decorate -5"
echo "6. Verificacion global:"
echo "   git bisect log   (si querés ver la sesión anterior)"
echo "   git show v1.1.0 --stat"
echo "================================================================="
