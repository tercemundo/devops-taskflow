MÓDULO 01 · GIT MASTERY

remote, tracking, push rechazado, rebase y
force-with-lease
Desafío · 12_remoto_rebase_y_force_with_lease

Objetivo
Resolver el ejercicio remote, tracking, push rechazado, rebase y force-with-lease del
módulo 01. El script generador deja el escenario armado; la tarea es completar la consigna y
verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-remote

Consigna
1. En $DEV_B revisa el estado respecto del remoto: git remote -v git branch -vv # muestra
upstream y [ahead/behind] git fetch origin && git status -sb
2. Trata de pushear un cambio local de DevB y observa el rechazo: echo 'Cambio de DevB.' >>
README.md git commit -am 'feat(devB): agregar seccion de DevB' git push origin main # -> !
[rejected] (non-fast-forward)
3. Integra lo del remoto con rebase y resuelve el conflicto en README.md: git pull --rebase origin
main # editá README.md quitando los marcadores <<< === >>> y dejando AMBAS lineas git
add README.md && git rebase --continue git push origin main
4. Reescribí historia local y volvé a intentar (esto es lo peligroso): git commit --amend --no-edit git
push origin main # de nuevo rechazado git push --force-with-lease origin main # seguro: falla si
alguien mas avanza # git push --force seria el modo inseguro: pisaria commits ajenos
5. Verificá tracking resultante y el historial de ambos clones: git branch -vv git log --oneline -graph --all git -C $DEV_A log --oneline -3
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — estado de tracking de DevB
git remote -v

origin
origin

/tmp/lab-git-remote/project.git (fetch)
/tmp/lab-git-remote/project.git (push)

git fetch origin
git status -sb

main...origin/main [behind 1]

git branch -vv

main 6a1c2e9 [origin/main: behind 1] feat: version inicial del proyecto

Lectura de `[behind 1]`:
- `ahead N` → tenés N commits que el remoto **no** tiene.
- `behind N` → el remoto tiene N commits que **vos** no tenés.
- `ahead 1, behind 1` → **divergieron** (ahí viene el conflicto).
`<` = los que trajo el `fetch`, `>` = los que saldrían con `push`. También:

git rev-list --left-right --count HEAD...origin/main # 0 1 → 0 propios, 1 del remoto

---

Paso 2 — el push rechazado
echo "Cambio de DevB." >> README.md
git commit -am "feat(devB): agregar seccion de DevB"
git push origin main

! [rejected]
main -> main (non-fast-forward)
error: failed to push some refs to '...'
hint: Updates were rejected because the tip of your current branch is behind
hint: its remote counterpart.

Significado exacto: tu main y la remota tienen ancestros en común pero **no podés avanzar
linealmente**: para pushear tendrías que no tener commits locales (pull) o re-escribir tu historia
(rebase/amend).

Paso 3 — `pull --rebase` y resolución del conflicto
git pull --rebase origin main

Auto-merging README.md
CONFLICT (content): Merge conflict in README.md
error: could not apply 6b8f111... feat(devB): agregar seccion de DevB
hint: Resolve all conflicts manually ...

El archivo queda:
# taskflow
<<<<<<< HEAD
Cambio de DevA.
=======
Cambio de DevB.
>>>>>>> 6b8f111 (feat(devB): agregar seccion de DevB)

En un rebase, HEAD es el lado que ya está recibiendo (lo del remoto / upstream) y
el >>>>>>> es tu commit que se está reaplicando. Al revés que en un merge normal.

Resolución (conservando ambos cambios):
# taskflow
Cambio de DevA.
Cambio de DevB.

git add README.md
GIT_EDITOR=true git rebase --continue
git push origin main

To /tmp/lab-git-remote/project.git
6a1c2e9..c4e7a90 main -> main

git status -sb

# ## main...origin/main

(sin adelanto/diferencia)

### --no-rebase (la alternativa)
git pull --no-rebase origin main

# merge commit

pull --rebase pull --no-rebase Historialinealmerge commits Reescribe tus commitssí (aplica los
tuyos encima)no Riesgo en ramas compartidastus SHAs cambianseguro Uso típicorama propia /
integrar lo del remotoramas compartidas con historial ya publicado

Paso 4 — `--force-with-lease`
git commit --amend --no-edit
git push origin main

# reescribís tu último commit
# → ! [rejected] otra vez

Ahora tenés que reescribir lo que ya subió:
git push --force-with-lease origin main
# git push --force origin main

#
#

✅ seguro
❌ inseguro, sólo si sabés que nadie más trabajó

--force ( -f ) --force-with-lease Qué hacePisa la remota con tu historia sin preguntarPisa sólo

si la remota sigue en el estado que vos tenías cacheado ( FETCH_HEAD ) Si alguien pusheó en el

⚠️

❌

medio
destruye sus commits
rechaza tu push (te avisa) Equipopeligrosoel estándar
recomendado Alias git push --force-if-includes aún más estricto—
También se puede proteger la rama en GitHub (Settings → Branches → Require a pull request
before merging + desactivar force push), que es la protección real en equipo.
git config push.default simple
git branch -vv

# comportamiento por defecto moderno
# mirá el upstream configurado

Paso 5 — tracking
git branch --set-upstream-to=origin/main main
git push -u origin main
recomendada)
git branch -vv
git config --get-regexp '^branch\.main\.'

# cómo se arregla el error de "no tracking"
# crea el upstream al pushear (forma

# remote= / merge=

branch.main.remote=origin
branch.main.merge=refs/heads/main

Para clonar ya con tracking: git clone -b main git@github.com:org/repo.git
(o git clone --origin origin y después push -u la primera vez).

Verificación final
bash 01/soluciones/12_remoto_rebase_y_force_with_lease.answers.sh

Chequea: ambas líneas en README.md , sin marcadores de conflicto, upstream configurado, devB sin
behind , working tree limpio y ambos cambios presentes en el remoto.
git log --oneline --graph --all
git -C /tmp/lab-git-remote/devA fetch origin && git -C /tmp/lab-git-remote/devA status -sb
# → [behind 1]: DevA quedó atrás porque DevB reescribió con --force-with-lease

Errores comunes
ProblemaCausaSolución There is no tracking information for the current branch Sin
upstream git branch --set-upstream-to=origin/main main o git push -u origin main non-fastforward Divergieron git pull --rebase y resolver, o --force si estás seguro stale average
time / fetch first Cache local viejo git fetch y volvé a intentar ! [rejected] (non-fast-forward)
(fetch first) con --force Hay commits remotosUsá --force-with-lease y revisá git log
origin/main refusing to merge unrelated histories Repos con historias separadas git pull -allow-unrelated-histories (o rebase) error: cannot lock ref Operación git concurrenteEsperar /
borrar .git/index.lock sólo si no hay proceso corriendo El push subió la rama
equivocada push.default / rama mal seteada git push origin HEAD:main o revisar git branch -vv

devops-taskflow · módulo 01 · 12_remoto_rebase_y_force_with_lease

