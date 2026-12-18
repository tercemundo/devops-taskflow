MÓDULO 01 · GIT MASTERY

cherry-pick, revert y por que NO usar reset en
main
Desafío · 10_cherry_pick_revert_integracion

Objetivo
Resolver el ejercicio cherry-pick, revert y por que NO usar reset en main del módulo 01. El
script generador deja el escenario armado; la tarea es completar la consigna y verificar el
resultado.

Escenario
Directorio del escenario

/tmp/lab-git-cherry

Consigna
1. Mira el historial de las dos ramas: git log --oneline --graph --all
2. Trae SOLO el commit 'fix(ranking)' de la rama fix/ranking a main, sin mergear toda la rama (el
commit de docs NO debe pasar a main): FIX=\$(git rev-list --reverse fix/ranking ^main | head -1)
git cherry-pick \ $FIX
3. Verifica que docs/ranking.md NO existe en main y que ranking.py si cambio: ls docs 2>/dev/null
|| echo 'docs no existe (correcto)' git show --stat HEAD
4. El commit 'feat: agregar notificador' introdujo una credencial: hay que DESHACERLO de forma
publica. Usá revert (NO reset --hard, porque main ya se puede haber compartido con el equipo):
BAD=\$(git log --format=%H --grep='notificador' -1) git revert --no-edit \ $BAD
5. Confirmá: el token sigue presente en el historial (por eso se ROTAN las credenciales), pero NO
en el arbol actual: git log -p --oneline | grep -c ghp_ grep -R ghp_ . --exclude-dir=.git || echo 'OK:
no hay token en el working tree'
6. Historial final y estado: git log --oneline --graph --all git status
7. Bonus: revert de un MERGE se hace con: git revert -m 1 <sha-del-merge>
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — `cherry-pick`: traer un commit puntual
FIX=$(git rev-list --reverse fix/ranking ^main | head -1)
echo "$FIX"
# 8c4a210 = 'fix(ranking): ponderar tareas por peso'
git cherry-pick "$FIX"

git rev-list --reverse fix/ranking ^main = commits de fix/ranking que no están

en main , del más viejo al más nuevo. | head -1 toma sólo el primero (el fix).
Alternativas: git cherry-pick fix/ranking~1 , o seleccionar en git log --oneline
y usar el SHA.

Verificación de que el de docs no vino:
ls docs 2>/dev/null || echo "docs no existe (correcto)"
git show --stat HEAD
git log --oneline -3

# → correcto

a1b2c3d (HEAD -> main) fix(ranking): ponderar tareas por peso
...
1 file changed, 3 insertions(+), 2 deletions(-)
# ranking.py, sin docs/

git diff main fix/ranking --stat
# → docs/ranking.md (está en la rama y NO en main)

← el diff real entre ambas

Cuándo conviene cherry-pick vs merge :

Merge: integra toda la rama y conserva la relación (grafos cruzados).
Cherry-pick: copia un parche puntual como commit nuevo (grafo recto). Ideal para
llevar un fix a main sin arrastrar el resto, o a una rama de release.

Paso 2 — `revert`: deshacer sin reescribir historia
BAD=$(git log --format=%H --grep="notificador" -1)
git revert --no-edit "$BAD"

[main a9c8e44] Revert "feat: agregar notificador (incluye credencial por accidente)"
1 file changed, 9 deletions(-)

### ¿Por qué revert y no reset --hard ?
git reset --hard <sha> git revert <sha> Qué haceMueve el puntero de la rama: el commit deja

✅

✅

de existirCrea un commit nuevo que deshace los cambios HistoriaReescribe el históricoAñade
al histórico En una rama local sin compartir
correcto
también, pero de más En main ya
pusheado
obliga a push --force y rompe a los demás
seguro y estándar Traza de
auditoríaSe pierdeSe conserva ( Revert "..." )

⚠️

✅

Regla: revert para lo publicado, reset sólo para lo local y descartado.

Verificación:
ls notifier.py 2>/dev/null || echo "notifier.py eliminado del árbol ✓"
grep -R "ghp_" . --exclude-dir=.git || echo "sin token en el working tree ✓"
git log -p --oneline | grep -c ghp_
# > 0 : el token SIGUE en el historial
git log --oneline --graph --all
git status

El detalle importante: `revert` no borra secretos del historial
git revert saca el archivo del árbol actual, **pero el token sigue en cada commit anterior**,
accesible con git log -p y en cualquier clone anterior.

Cuando eso pasa en la realidad, hay que hacer dos cosas:
1. Rotar la credencial en el sistema emisor (GitHub: Settings → Developer settings → Tokens →
Regenerate / revocar). Esto es lo que realmente neutraliza la fuga. 2. Opcional: limpiar el
histórico con git filter-repo + push --force (coordinado con todo el equipo), si el repo es
privado y el token no se usó nunca.
# revisar todo el histórico de un archivo
git log --oneline --follow -- notifier.py
git log -p --all | grep -n "ghp_"

Verificación final
bash 01/soluciones/10_cherry_pick_revert_integracion.answers.sh

Chequea: ranking.py con el fix de peso , commit de docs ausente de main , notifier.py eliminado,
commit Revert presente, fix/ranking intacta y working tree limpio.
git log --oneline --graph --all
git show --stat HEAD~1
# el cherry-pick
git show --stat HEAD
# el revert

Bonus: revertir un merge
Si hay que deshacer un merge que ya se integró:
git revert -m 1 <sha-del-merge>

-m 1 = "mantené el lado del parent 1 (la rama destino) y deshacé el lado 2".

⚠️ Rehacer el merge más adelante con

git merge no va a retraer los cambios: hay que

usar git revert <sha-del-revert> primero y recién ahí re-mergear.

Errores comunes
ProblemaCausaSolución error: commit is empty en cherry-pickYa estaba aplicado git cherry-pick
--skip Conflicto al cherry-pickCambios superpuestosResolver, git add , git cherry-pick -continue Cherry-pickó la rama enteraSe usó el nombre de ramaUsá SHA puntual o rama~1 revert
dejó el historial "al revés"Se revirtió un merge sin -m git revert -m 1 <merge-sha> El token sigue
apareciendo revert no borra historialRotar credencial (+ filter-repo si aplica) git log --grep no
encuentra el commitTexto parcial del mensajeUsá git log --oneline y pasá el SHA a mano

devops-taskflow · módulo 01 · 10_cherry_pick_revert_integracion

