#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Ejercicio 03: amend, restore, reset, revert, reflog, tag
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 03 · Historial y rescate
#
# Uso:   bash 01/soluciones/03_historial_amend_reset_revert_reflog_tag.answers.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/03_historial_amend_reset_revert_reflog_tag.sh"
WORK_DIR="/tmp/lab-git-03-historial"
REPO="$WORK_DIR/repo"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }

if [[ ! -e "$REPO/.git" ]]; then
  step "Escenario no encontrado: ejecutando el setup"
  bash "$SETUP" >/dev/null
fi
cd "$REPO"

step "Paso 0 — estado de partida"
git status -s
git log --oneline

step "Paso 1 — git commit --amend: archivo olvidado y typo"
echo "--- antes ---"
git log -1 --format='%h %s'
git add config.yml
git commit -q --amend --no-edit
echo "--- con config.yml incorporado ---"
git show --stat --format='%h %s' HEAD
git commit -q --amend -m "fix: valida puerto Gitea"
echo "--- con el mensaje corregido ---"
git log -1 --format='%h %s'
ok "amend incorporó config.yml y arregló el mensaje"

step "Paso 2 — git restore: staging y working directory"
git add docs.md
echo "--- git restore --staged docs.md ---"
git restore --staged docs.md
git status -s
echo "  (sale del indice, la edicion sigue en el disco)"
git restore docs.md
git status -s
echo "  (ahora si: la edicion se descarta)"
ok "restore distingue indice de disco"

step "Paso 3 — los tres modos de git reset (rama de practica)"
git branch -D practica-reset 2>/dev/null || true
git switch -q -c practica-reset

echo "uno" > temporal.txt
git add temporal.txt
git commit -q -m "chore: temporal uno"
echo "dos" > temporal2.txt
git add temporal2.txt
git commit -q -m "chore: temporal dos"

echo "--- git reset --soft HEAD~1 : mueve HEAD, conserva staging ---"
git reset --soft HEAD~1
git status -s

echo "--- git reset HEAD~1 (--mixed, el defecto) : limpia staging ---"
git reset HEAD~1
git status -s

echo "--- git reset --hard HEAD~1 : borra commit y ediciones ---"
git add temporal.txt temporal2.txt
git commit -q -m "chore: reintenta los dos temporales"
echo "basura" >> temporal.txt
git reset --hard HEAD~1
git status -s
ls temporal.txt temporal2.txt 2>/dev/null || echo "  los archivos temporales desaparecieron"
git switch -q main
ok "los tres modos se comportan como corresponde"

step "Paso 4 — git revert: deshacer c3 sin reescribir historia"
echo "--- historial actual ---"
git log --oneline
MALO="$(git log --format='%H %s' | grep 'feat: cambia el puerto del servicio a 8080' | cut -d' ' -f1)"
echo "commit a revertir: $MALO"
git revert --no-edit "$MALO"
echo "--- server.js despues del revert ---"
grep -n "puerto =" server.js
git log --oneline -3
ok "revert generó un commit inverso y main volvió a 3000"

step "Paso 5 — git reflog: rescatar el trabajo que se perdió"
echo "--- se escribe en main, la rama local todavia no la compartio nadie ---"
echo "trabajo importante" > rescate.txt
git add rescate.txt
git commit -q -m "feat: trabajo que se va a perder"
echo "--- el desastre ---"
git reset --hard HEAD~1
ls rescate.txt 2>/dev/null || echo "  rescate.txt ya no existe"
echo "--- git reflog ---"
git reflog -n 5
echo "--- git reset --hard HEAD@{1} ---"
git reset --hard "HEAD@{1}"
ls -l rescate.txt
git log --oneline -2
ok "reflog recordaba el commit y el archivo volvió"

step "Paso 6 — git tag: release anotado"
git tag -a v1.0.0 -m "Primer release estable"
echo "--- git tag -l 'v1.*' ---"
git tag -l "v1.*"
echo "--- git tag -l ---"
git tag -l
echo "--- tipo de objeto ---"
git cat-file -t v1.0.0
git cat-file -p v1.0.0 | sed -n '1,4p'
ok "etiqueta anotada creada (en el lab 05 se publica con git push origin v1.0.0)"

step "Estado final"
git status
git log --oneline --graph --decorate -n 8

# ----------------------------------------------------------------------------
# VERIFICACIONES
# ----------------------------------------------------------------------------
step "Verificaciones"
fail=0
check() { if eval "$2"; then ok "$1"; else printf '    \033[31mFALLA:\033[0m %s\n' "$1"; fail=1; fi; }

check "en rama main"                            '[[ "$(git symbolic-ref --short HEAD)" == "main" ]]'
check "el typo desapareció del mensaje"         '! git log --format=%s | grep -q "puerro"'
check "el mensaje corregido está en el historial" 'git log --format=%s | grep -q "^fix: valida puerto Gitea$"'
check "config.yml quedó versionado"             'git ls-files --error-unmatch config.yml >/dev/null 2>&1'
check "config.yml entró en el commit enmendado" \
  'git show --stat --format="" "$(git log --format=%H --grep="^fix: valida puerto Gitea$" -1)" | grep -q "config.yml"'
check "docs.md ya no tiene cambios pendientes"  'git diff --quiet -- docs.md'
check "docs.md NO está en la staging area"      '[[ -z "$(git diff --cached --name-only -- docs.md)" ]]'
check "working tree limpio"                     '[[ -z "$(git status --porcelain)" ]]'
check "existe el commit de revert"              'git log --format=%s | grep -q "^Revert"'
check "server.js volvió a puerto 3000"          'grep -q "^const puerto = 3000;$" server.js'
check "server.js ya no tiene 8080"              '! grep -q "puerto = 8080" server.js'
check "el trabajo rescatado está trackeado"     'git ls-files --error-unmatch rescate.txt >/dev/null 2>&1'
check "rescate.txt existe en disco"             '[[ -f rescate.txt ]]'
check "los temporales ya no existen"            '! [[ -e temporal.txt || -e temporal2.txt ]]'
check "hay etiqueta v1.0.0"                     '[[ "$(git tag -l "v1.*")" == "v1.0.0" ]]'
check "la etiqueta es anotada"                  '[[ "$(git cat-file -t v1.0.0)" == "tag" ]]'
check "la etiqueta apunta a main"               '[[ "$(git rev-parse v1.0.0^{commit})" == "$(git rev-parse main)" ]]'
check "el mensaje del tag es el esperado"       '[[ "$(git tag -l --format="%(contents:subject)" v1.0.0)" == "Primer release estable" ]]'

echo
if [[ $fail -eq 0 ]]; then
  echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
else
  echo -e "\033[1;31mRESULTADO: HAY VERIFICACIONES FALLIDAS\033[0m"
fi
exit $fail
