MÓDULO 01 · GIT MASTERY

02_ciclo_local_staging_diff_gitignore
Desafío · 02_ciclo_local_staging_diff_gitignore

Objetivo
Resolver el ejercicio 02_ciclo_local_staging_diff_gitignore del módulo 01. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-02-ciclo-local

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Los tres estados en la vista corta
git status -s

Formato de git status -s (dos columnas):
XY archivo

primera columna = staging (index): qué hay contra HEAD
segunda columna = árbol de trabajo: qué hay contra el índice
?? = sin trackear

Casos que vas a ver: M (staged), M (modificado afuera), MM (los dos), A (nuevo en staging), ??
(ignorado/no trackeado).

`.gitignore`: excluir sin perder lo importante
Creá .gitignore :
.env
node_modules/
dist/
*.log
!importante.log

Comprobalo con -v (muestra qué regla decidió):
git check-ignore -v .env node_modules/util.js dist/bundle.js errores.log
git check-ignore -v importante.log
# NO debe dar salida
git status -s
# .env y compañía desaparecieron

Puntos clave:
*.log excluye todos los logs, !importante.log los vuelve a incluir

(el orden importa: la negación va después).
.gitignore sólo ignora archivos no trackeados: si un archivo ya está

en el índice, ignorarlo no lo saca.
Nunca subas un .env real: la única forma segura es que Git jamás lo
vea. Verificá con git ls-files | grep -c '^\.env$' → 0 .

Deshacer el staging heredado
git restore --staged .
git status -s
# ahora los cambios están en la 2da columna
git diff
# diff real contra HEAD
git diff --stat

git restore --staged no borra tus cambios: sólo los baja del índice al árbol de trabajo. Es el

camino seguro; git reset (sin flags) hace lo mismo pero es más fácil de usar mal.

Staging selectivo y commits atómicos
Un commit = una idea. No metas todo en uno solo:
git add app.py src/api.py
git diff --staged --stat
git commit -m "feat(api): capa de endpoints y ping en app.py"
git add config.yml
git commit -m "fix(config): agregar config.yml con el puerto 8080"
git add README.md .gitignore importante.log
git commit -m "docs(readme): documentar arranque y descartar logs"

Convención (Conventional Commits): tipo(alcance): descripción en imperativo, en minúscula, sin
punto final. Tipos: feat , fix , docs , refactor , test , chore .

Auditoría del historial
git status -s
# vacío: todo commiteado
git log --oneline --graph --decorate
git log -n 5
git show HEAD --stat
git diff
# vacío
git diff --staged
# vacío
git ls-files
# el inventario de lo trackeado

Que el secreto jamás entró
git ls-files | grep -E '^\.env$|^node_modules/|^dist/|^errores\.log$' || echo "limpio"
git log --all --oneline -- .env
# sin salida: nunca hubo commit de .env
git check-ignore -v .env

Si un secreto llegó a entrar en un commit, el .gitignore no alcanza: hay que sacarlo del historial
( git filter-repo / git filter-branch ). Por eso el orden correcto es: escribir el .gitignore antes
del primer commit.

Verificaciones
#Qué compruebaCómo lo hace 1Existe .gitignore test -f .gitignore 2–5Excluye .env ,
node_modules/ , dist/ , *.log git check-ignore -q … 6No excluye importante.log ! git checkignore -q importante.log 7–10 .env , node_modules/ , dist/ , errores.log nunca se trackearon git
ls-files sin esas rutas 11–13 importante.log , config.yml , src/api.py sí están trackeados git lsfiles --error-unmatch 14El cambio de app.py (el ping ) llegó grep -q "def ping" app.py 15–17Hay
commits feat( , fix( y docs( git log --format=%s 18Al menos 4 commits git rev-list --count
HEAD ≥ 4 19–21Working tree, diff y --staged limpiossin salida en --porcelain 22HEAD apunta a
main git symbolic-ref --short HEAD

Errores frecuentes
1. El .env sigue apareciendo en git status . O lo trackeaste antes de ignorarlo ( git rm -cached .env ), o escribiste mal la regla ( \.env o env ). Mirá git check-ignore -v .env para ver qué
regla aplica. 2. git commit crea un commit gigante con todo. Olvidaste git restore --staged
. : el staging heredado del escenario traía todo. Revisá siempre git diff --staged --stat antes
de commitear. 3. ** importante.log desapareció por *.log .** Falta la línea !importante.log

después de *.log . 4. Commits con mensajes ambiguos. No se pueden reescribir
cómodamente después (el ejercicio 03 practica amend , pero sólo en commits no publicados).

devops-taskflow · módulo 01 · 02_ciclo_local_staging_diff_gitignore

