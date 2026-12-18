MÓDULO 01 · GIT MASTERY

03_historial_amend_reset_revert_reflog_tag
Desafío · 03_historial_amend_reset_revert_reflog_tag

Objetivo
Resolver el ejercicio 03_historial_amend_reset_revert_reflog_tag del módulo 01. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-03-historial

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
`git commit --amend`: arreglar el último commit
El escenario deja un config.yml fuera del último commit y un typo en el mensaje ( puerro ).
git status -s
git add config.yml
git commit --amend --no-edit
# incorpora config.yml al mismo commit
git commit --amend -m "fix: valida puerto Gitea"
# corrige el mensaje
git log --oneline -3

--no-edit = mantener el mensaje.

Ojo: --amend cambia el hash. Si ya estaba pusheado, después necesitás
git push --force-with-lease (lo ve en el ejercicio 12).

`git restore`: staging y árbol de trabajo
git add docs.md
git restore --staged docs.md
git status -s
git restore docs.md
git status -s

# baja del índice, la edición queda en disco
# " M docs.md"
# descarta la edición de verdad
# limpio

ComandoQué hace¿Borra trabajo? git restore --staged <f> deshace el add no git restore
<f> descarta la ediciónsí git restore --source=HEAD~1 <f> trae una versión viejasobreescribe

Los tres modos de `git reset`
Se practican en una rama desechable:
git switch -c practica-reset
echo uno > temporal.txt && git add temporal.txt && git commit -m "chore: temporal uno"
echo dos > temporal2.txt && git add temporal2.txt && git commit -m "chore: temporal dos"

ComandoRama (HEAD)IndexÁrbol de trabajo git reset --soft HEAD~1 retrocedeconserva los
cambios como stagedconserva git reset --mixed HEAD~1 (= git reset
HEAD~1 )retrocedelimpiaconserva los archivos git reset --hard HEAD~1 retrocedelimpiaborra los
archivos
git reset --soft HEAD~1 && git status -s
# "A temporal2.txt"
git reset HEAD~1
&& git status -s
# "?? temporal2.txt"
git add temporal.txt temporal2.txt && git commit -m "chore: reintenta"
echo basura >> temporal.txt
git reset --hard HEAD~1 && git status -s
# desaparece todo
git switch main

--hard es destructivo. Antes de usarlo: git stash o git status .

`git revert`: deshacer sin reescribir historia
main ya es la rama compartida: acá no se usa reset .

git log --oneline
8080"
git revert --no-edit <hash>
grep "puerto =" server.js
git log --oneline -3

# ubicar el hash de "feat: cambia el puerto del servicio a

# vuelve a 3000
# el último es "Revert \"feat: ...\""

revert agrega un commit nuevo que anula el anterior: el historial conserva lo que pasó
(auditable) y nadie se rompe al hacer pull .

`git reflog`: rescatar el trabajo "perdido"
echo "trabajo importante" > rescate.txt
git add rescate.txt && git commit -m "feat: trabajo que se va a perder"
git reset --hard HEAD~1
# adiós
git reflog -n 5
# HEAD@{0} es donde estabas ahora
git reset --hard "HEAD@{1}"
# vuelta a la carga
ls rescate.txt && git log --oneline -2

El reflog guarda los movimientos de HEAD durante ~90 días. Es tu red de seguridad para: reset -hard accidental, commit --amend equivocado o un rebase mal hecho.
git reflog show main

# el reflog de una rama concreta

Etiquetas: releases con nombre
git tag -a v1.0.0 -m "Primer release estable"
git tag -l "v1.*"
git cat-file -t v1.0.0
# "tag" = anotada; "commit" = liviana
git show v1.0.0 --stat

Anotada ( -a ): tiene autor, fecha y mensaje; es la que se usa en
releases.
Liviana ( git tag v1.0.0 ): sólo apunta al commit, sirve de referencia.
Las etiquetas no viajan con un push normal: git push origin v1.0.0
(o --follow-tags ).

Verificaciones
#Qué compruebaCómo lo hace 1HEAD en main git symbolic-ref --short HEAD 2El typo puerro ya
no está git log --format=%s sin puerro 3El mensaje corregido existe grep "^fix: valida puerto
Gitea" 4–5 config.yml trackeado y dentro del commit enmendado ls-files --error-unmatch + git
show --name-only HEAD 6–7 docs.md sin cambios pendientes y fuera del staging git diff --quiet +
git diff --cached --name-only vacío 8Working tree limpio git status --porcelain vacío 9–
11Existe el commit Revert … y server.js volvió a 3000 git log + grep 12–13 rescate.txt
trackeado y en disco ls-files --error-unmatch 14Los temporales ya no existen ! [[ -e
temporal.txt … ]] 15Existe v1.0.0 git tag -l "v1.*" 16Es anotada git cat-file -t v1.0.0 =
tag 17Apunta a main rev-parse v1.0.0^{commit} = rev-parse main 18Mensaje del tag correcto %
(contents:subject)

Errores frecuentes
1. --amend en un commit ya pusheado. Rompe a los que hicieron pull . Usá revert , o --forcewith-lease sólo si el equipo está avisado. 2. git reset --hard sin mirar. Perdés ediciones sin
commitear. Mirá git status primero y recordá que el reflog te puede rescatar. 3. revert de un

merge. Puede pedir -m 1 (qué padre es el "principal"). En este ejercicio el commit es lineal y no
hace falta. 4. Etiqueta liviana donde se esperaba anotada. git cat-file -t devuelve commit
en vez de tag : repetí con -a . 5. Confundir restore con clean . restore trabaja sobre archivos
trackeados; los archivos sin trackear se borran con git clean -fd (cuidado: no hay reflog para
ellos).

devops-taskflow · módulo 01 · 03_historial_amend_reset_revert_reflog_tag

