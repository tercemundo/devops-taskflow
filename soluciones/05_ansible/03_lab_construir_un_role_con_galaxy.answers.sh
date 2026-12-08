#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03: construir un role con ansible-galaxy
# Módulo: 05_ansible
# Uso: bash soluciones/05_ansible/03_lab_construir_un_role_con_galaxy.answers.sh
# Crea el role roles/tf_web completo y lo consume con 3 configuraciones
# distintas para demostrar la reutilización (por qué usamos roles).
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../../scripts/05_ansible/03_lab_construir_un_role_con_galaxy.sh"
WORK_DIR="/tmp/lab-ansible-role"

if [[ -x /tmp/opencode/venv-ansible/bin/ansible-playbook ]]; then
  VENV=/tmp/opencode/venv-ansible/bin
  AP=$VENV/ansible-playbook
  AG=$VENV/ansible-galaxy
else
  AP=ansible-playbook
  AG=ansible-galaxy
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v "$AP" >/dev/null 2>&1 || die "no hay ansible-playbook"
command -v "$AG" >/dev/null 2>&1 || die "no hay ansible-galaxy"

if [[ ! -f "$WORK_DIR/site.yml" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$WORK_DIR"

step "Paso 1 — ansible-galaxy init: esqueleto estándar del role"
if [[ ! -d roles/tf_web ]]; then
  "$AG" init roles/tf_web >/dev/null
fi
find roles/tf_web -maxdepth 1 -type d | sort | sed 's/^/  /'

step "Paso 2 — completar el role: tasks, template, defaults y meta"
cat << 'EOF' > roles/tf_web/tasks/main.yml
---
- name: Asegurar el directorio de salida
  ansible.builtin.file:
    path: "{{ tf_web_destino }}"
    state: directory

- name: Renderizar la página con las variables del role
  ansible.builtin.template:
    src: index.html.j2
    dest: "{{ tf_web_destino }}/index.html"
    mode: "0644"
EOF

cat << 'EOF' > roles/tf_web/templates/index.html.j2
<h1>{{ tf_web_titulo }}</h1>
<p>escuchando en el puerto {{ tf_web_puerto }}</p>
EOF

cat << 'EOF' > roles/tf_web/defaults/main.yml
---
# API pública del role: TODAS sus variables con valores por defecto
tf_web_titulo: "TaskFlow (default)"
tf_web_puerto: 80
tf_web_destino: /tmp/lab-ansible-role/salida
EOF

cat << 'EOF' > roles/tf_web/meta/main.yml
---
galaxy_info:
  author: taskflow
  description: Role de ejemplo que publica una página estática configurable
  license: MIT
  min_ansible_version: "2.15"
dependencies: []
EOF
echo "  role completo: $(find roles/tf_web -type f | wc -l) archivos"
"$AG" list -p roles 2>/dev/null | sed 's/^/  /' || true

step "Paso 3 — consumir el role (vars del play pisan a los defaults)"
"$AP" -i inventory.yml site.yml >/dev/null
echo "  producción: $(cat salida/index.html | tr '\n' ' ')"

step "Paso 4 — REUTILIZAR el MISMO role con otros valores (staging)"
"$AP" -i inventory.yml site-staging.yml >/dev/null
echo "  staging:    $(cat salida/index.html | tr '\n' ' ')"

step "Paso 5 — extra vars (-e) ganan a todo"
"$AP" -i inventory.yml site.yml -e tf_web_puerto=7000 >/dev/null
echo "  con -e:     $(cat salida/index.html | tr '\n' ' ')"

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "el role tiene la estructura estándar"      '[[ -d roles/tf_web/tasks && -d roles/tf_web/templates && -d roles/tf_web/defaults && -d roles/tf_web/meta ]]'
check "meta/main.yml declara el role"             'grep -q "min_ansible_version" roles/tf_web/meta/main.yml'
check "defaults documenta la API del role"        'grep -q "tf_web_puerto: 80" roles/tf_web/defaults/main.yml'
check "producción: vars del play ganan (8080)"    '[[ "$(cat salida/index.html | tr "\n" " ")" == *"TaskFlow PRODUCCION"* ]]'
check "extra vars pisan el puerto (7000)"         'grep -q "puerto 7000" salida/index.html'
# re-corro staging para dejar constancia verificable de la reutilización
"$AP" -i inventory.yml site-staging.yml >/dev/null
check "el MISMO role se reutilizó en staging"     'grep -q "TaskFlow STAGING" salida/index.html && grep -q "puerto 9090" salida/index.html'
check "ansible-galaxy list ve el role local"      '"$AG" list -p roles 2>/dev/null | grep -q tf_web'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
