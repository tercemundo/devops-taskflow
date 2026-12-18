MÓDULO 01 · GIT MASTERY

01_fundamentos_git_y_configuracion
Desafío · 01_fundamentos_git_y_configuracion

Objetivo
Resolver el ejercicio 01_fundamentos_git_y_configuracion del módulo 01. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-01-fundamentos

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Qué es Git y por qué no necesita un servidor
Git es un sistema de control de versiones distribuido: cada copia del proyecto es un
repositorio completo, con todo el historial. Por eso:
podés committear en el avión y sincronizar después;
dos personas pueden trabajar en paralelo y reconciliar el historial luego;
Gitea (o GitHub) es un punto de encuentro, no el cerebro: sin él, Git
sigue funcionando.
Las tres áreas de trabajo que van a usar todo el curso:
ÁreaQué guardaComandos típicos Árbol de trabajotus archivos editados ls , cat , tu editor Staging
(index)lo que va a entrar en el próximo commit git add , git restore --staged Repositorioel
historial confirmado git commit , git log , git show
git status es la brújula: decile dónde está cada archivo respecto de HEAD y de la rama actual.

Instalación y versión
git --version

# p.ej. git version 2.43.0

Si falta:
sudo apt-get install -y git

La identidad no es opcional: Git la incrusta en cada commit.
git config --global user.name "Ada Lovelace"
git config --global user.email "ada@taskflow.local"
git config --global --list

Con HOME apuntando al directorio del lab, ese --global escribe en
/tmp/lab-git-01-fundamentos/home/.gitconfig y no en tu ~/.gitconfig .

Alias y salida legible
git config --global alias.st status
git config --global alias.lg "log --oneline --graph --decorate -n 10"
git config --global alias.tree "log --oneline --graph --decorate --all"
git st
git lg

Inicializar el repositorio
cd /tmp/lab-git-01-fundamentos/equipo
git init
ls -la .git/
git status

.git/ es todo el repositorio: si lo borrás, perdés el historial. Los archivos del proyecto siguen en el

árbol de trabajo.

Primer commit
git add README.md notas.txt
git status -s
git commit -m "docs: agregar README y notas del equipo"
git log --oneline --graph --decorate

Diff antes y después de commitear
echo "- pedir credenciales de Gitea antes del viernes" >> notas.txt
git status -s
# M notas.txt
(modificado, sin staging)
git diff
# diff contra el índice
git diff --stat
git add notas.txt
git diff --staged --stat
# ya está en staging
git commit -m "docs(notas): anotar pedido de credenciales"
git status -s
# vacío

Configuración local del repo (leerla y usarla)
git config user.name
git config --local --list
git config --get user.email

--global → para todo el usuario (tu HOME).
--local → sólo este repo ( .git/config ), tiene prioridad.
--system → de la máquina, rara vez se toca.

Estado limpio y `.git/` revisado
git status
git ls-files
ls .git/

# "nothing to commit, working tree clean"
# lo que Git versiona

Verificaciones
#Qué compruebaCómo lo hace 1 git --version responde git --version 2Identidad global escrita
en el HOME aislado git config --global user.name ≠ vacío 3 .git existe y status está limpio test
-d .git + git status --porcelain vacío 4Hay al menos 2 commits git rev-list --count HEAD ≥ 2
5El alias tree responde git config --get alias.tree 6Hay un diff pendiente en el árbol de
trabajo git status --porcelain no vacío 7Ese diff no está en staging ni en el repo git diff -cached --quiet + git diff HEAD --quiet 8El repo tiene user.name en --local o --global git
config --get user.name

Errores frecuentes
1. Configuró la identidad con el HOME real. Si antes no hiciste export HOME=/tmp/lab-git-01fundamentos/home , escribiste en tu ~/.gitconfig . Verificá con echo $HOME . 2. git commit falla con
"Please tell me who you are". Falta user.email ; Git exige nombre y correo. 3. git status
sigue con archivos en rojo después de add . Mirá el primer columna de git status -s : M es
staging, M es árbol de trabajo. El diff de staging se ve con git diff --staged . 4. git init en el
directorio equivocado. Fijate con pwd antes: el .git debe quedar en /tmp/lab-git-01fundamentos/equipo/.git .

devops-taskflow · módulo 01 · 01_fundamentos_git_y_configuracion

