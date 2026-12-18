MÓDULO 01 · GIT MASTERY

git stash, recuperacion de trabajo y git
worktree
Desafío · 09_stash_worktree_flujo_paralelo

Objetivo
Resolver el ejercicio git stash, recuperacion de trabajo y git worktree del módulo 01. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-git-stash

Consigna
0. Estado inicial: git status -s -> M app.py (modificado sin commitear) -> ?? config.local.yaml
(nunca trackeado)
1. Guarda TODO el trabajo en curso en un stash con mensaje, sin commitearlo: git stash push -u m 'wip: dashboard en curso' (el -u incluye los archivos NO trackeados, sin eso config.local.yaml
queda atras)
2. Comprueba que el working tree quedo limpio y que el stash existe: git status -s git stash list
3. Arregla el bug de promedio() en main usando una rama auxiliar: git switch main git switch -c
hotfix/promedio # edita stats.py: dividí por len(valores), sin el +1 sed -i 's/len(valores) +
1/len(valores)/' stats.py git commit -am 'fix(stats): corregir division del promedio' git switch main
&& git merge --no-ff hotfix/promedio -m 'Merge branch hotfix/promedio' python3 -m pytest -q # o:
python3 -c 'from stats import promedio; print(promedio([10,20,30]))'
4. Recupera tu trabajo en curso sobre la rama feature: git switch feature/nuevo-dashboard git
stash pop git status -s ; git diff
5. Inspecciona el stash sin restaurarlo: git stash show -p stash@{0}
6. Necesitas preparar release/v1 SIN perder el checkout de la rama feature: worktree git worktree
add -b release/v1 /tmp/lab-git-stash/release-v1 main # trabajá en /tmp/lab-git-stash/release-v1 y
commiteá desde ahí git worktree list
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — guardar el trabajo con `stash`
git stash push -u -m "wip: dashboard en curso"

Saved working directory and index state On feature/nuevo-dashboard: wip: dashboard en curso

Verificación:
git status -s
# vacío
git stash list
stash@{0}: On feature/nuevo-dashboard: wip: dashboard en curso

⚠️ El

-u es lo importante: sin él, config.local.yaml (nunca trackeado)

no entra al stash y queda tirado en el directorio. Comprobalo: git stash push -m "x"
y mirá que el ?? sigue ahí.

Inspeccionar sin restaurar:
git stash show -p stash@{0}
git stash show --stat

# diff completo de lo guardado
# resumen de archivos

Otros usos:
git stash -u
git stash pop
git stash apply stash@{0}
git stash drop stash@{0}
git stash clear

# atajo de push -u
# recupera Y borra de la lista
# recupera sin quitarlo (para varios usos)
# borra uno puntual
# borra todos (¡cuidado, no se recupera fácil!)

Paso 2 — arreglar el bug en `main`
Con el working tree limpio, cambiar de rama es seguro:
git switch main
git switch -c hotfix/promedio

Corregir stats.py (el bug: dividía por len + 1 ):
sed -i 's/len(valores) + 1/len(valores)/' stats.py
git diff
git commit -am "fix(stats): corregir division del promedio"

Merge con --no-ff (la consigna pide el merge explícito):
git switch main
git merge --no-ff hotfix/promedio -m "Merge branch hotfix/promedio"

Verificar la corrección:

python3 -c 'from stats import promedio; print(promedio([10,20,30]))'

# → 20.0

Paso 3 — recuperar el trabajo en curso
git switch feature/nuevo-dashboard
git stash pop

On branch feature/nuevo-dashboard
Dropped stash@{0} (xxx)

git status -s
# M app.py
?? config.local.yaml
git diff
# el WIP del dashboard sigue ahí
grep -n "def dashboard" app.py

← volvió todo

Paso 4 — `git worktree` para trabajar en dos ramas en paralelo
Problema: querés editar release/v1 pero feature/nuevo-dashboard está a medias.
git worktree add -b release/v1 /tmp/lab-git-stash/release-v1 main

Preparing worktree (new branch 'release/v1')
HEAD is now at ... feat: version inicial de taskflow-web (con bug en stats)

Trabajá desde otro directorio, con el mismo repo (misma historia, mismos objetos):
cd /tmp/lab-git-stash/release-v1
printf '## Cambios de release\n- fix de promedio incluido\n' >> README.md
git commit -am "docs(release): notas de la version v1"

Volvé al repo original:
cd /tmp/lab-git-stash/taskflow-web
git worktree list

/tmp/lab-git-stash/taskflow-web
/tmp/lab-git-stash/release-v1

7c1d4e2 [feature/nuevo-dashboard]
9a2b3c4 [release/v1]

✅

git branch -vv
# las dos ramas aparecen, cada una con su worktree
git switch release/v1
#
ahora sí se puede: no está checkouteada en ningún lado
git switch feature/nuevo-dashboard

Por qué no se puede checkoutar una rama ya checkouteada: git lo prohíbe para evitar
que dos working trees se pisen. git worktree es exactamente la solución a eso
(a diferencia de git clone , no duplica la historia ni los objetos).

Verificación final (lo que hace el `answers.sh`)
bash 01/soluciones/09_stash_worktree_flujo_paralelo.answers.sh

Chequea: stash vacío, dashboard en app.py , config.local.yaml restaurado, stats.py sin el +1 ,
merge en main , worktree release/v1 con su commit, ramas intactas.
git stash list
# vacío
git log --oneline --graph --all
git worktree list
python3 -c 'from stats import promedio; assert promedio([10,20,30])==20; print("tests OK")'

Errores comunes
ProblemaCausaSolución El archivo ?? no se guardó en el stashFalta -u git stash push -u -m
"msg" git switch no cambia por cambios suciosHay trabajo sin guardar git stash push -u primero
fatal: .git file points nowhere Borraste un directorio con rm -rf git worktree prune fatal:
'release/v1' is already checked out at... Ya está en uso en otro worktreeUsá otro nombre o git
worktree remove git stash pop → conflictomain cambió los mismos archivosResolvé y git add , el
stash ya se borró de la lista Borré un stash por error stash drop/clear Sólo queda en
.git/logs/refs/stash ; atención antes de clear

devops-taskflow · módulo 01 · 09_stash_worktree_flujo_paralelo

