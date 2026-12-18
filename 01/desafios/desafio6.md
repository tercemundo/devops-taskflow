MÓDULO 01 · GIT MASTERY

06_integracion_pr_proteccion_y_actions
Desafío · 06_integracion_pr_proteccion_y_actions

Objetivo
Resolver el ejercicio 06_integracion_pr_proteccion_y_actions del módulo 01. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-06-integracion

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Stack y runner
curl -fsS http://localhost:3000/api/healthz
curl -fsS -u "$GITEA_ADMIN_USER:$GITEA_ADMIN_PASSWORD" \
http://localhost:3000/api/v1/admin/actions/runners

El runner taskflow-docker-01 debe estar online con labels ubuntu-latest, linux, lab-host . Sin
runner, ningún run arranca.
Verificación sin credenciales de admin: GET /api/v1/repos/<owner>/<repo> incluye "has_actions":
true .

Publicar `main` y ver nacer el run
cd /tmp/lab-git-06-integracion/proyecto
git remote add origin http://localhost:3000/taskflow/mi-app-gitea-ci.git
export GIT_ASKPASS=... GIT_TERMINAL_PROMPT=0
# lo prepara el escenario
git push -u origin main

El push dispara el workflow. Consultalo:
curl -fsS -H "Authorization: token $GITEA_TOKEN" \
"http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/actions/runs?limit=10"

Cada run trae status ( queued , in_progress , completed ) y conclusion ( success , failure ,
cancelled ). Para ver el log: el endpoint …/actions/runs/<id>/logs devuelve un ZIP.

Proteger `main`: nada de push directo
curl -fsS -X POST "http://localhost:3000/api/v1/repos/taskflow/mi-app-giteaci/branch_protections" \
-H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
-d
'{"branch_name":"main","enable_push":false,"enable_pull_request":true,"require_approvals":0}'

Ahora probá que falla:
echo 'sin proteger' >> README.md
git commit -am "chore: intento de push directo"
git push origin main
# remote: Not allowed to push to protected branch main
# ! [remote rejected] main -> main (pre-receive hook declined)
git reset --hard origin/main
# deshacemos el intento descartado

El hook pre-receive rechaza el push antes de que entre: no hay nada que limpiar del lado del
servidor.
La misma regla se puede aplicar por API cuando querés programarla:
POST /repos/<o>/<r>/branch_protections
{branch_name, enable_push:false,
enable_pull_request:true, require_approvals:0}
GET /repos/<o>/<r>/branch_protections
# leer

Rama, Pull Request y merge
git switch -c feature/resta
# agregá def restar(a, b): return a - b
git commit -am "feat: agrega restar"
git push -u origin feature/resta

en app.py

curl -fsS -X POST "http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/pulls" \
-H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
-d '{"title":"feat: agrega restar","head":"feature/resta","base":"main"}'
# mergear el PR (el cuerpo es Do:"merge")
curl -sS -X POST "http://localhost:3000/api/v1/repos/taskflow/mi-app-gitea-ci/pulls/<n>/merge" \
-H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
-d '{"Do":"merge","merge_message":"Merge branch feature/resta"}'

Dos detalles de la API que cuestan horas si no los sabés:
Gitea responde 200 con cuerpo vacío cuando el merge sale bien: validá
por código HTTP o por GET /pulls/<n> ( "merged": true ), no asumiendo JSON.
Si el PR ya estaba mergeado, el mismo endpoint devuelve 405
{"message":"The PR is already merged"} : el merge es idempotente.

Cerrar el ciclo en el clone:
git fetch origin && git switch main && git pull --ff-only
git log --oneline --graph -n 6
# el merge de PR quedó en main
grep -q "def restar" app.py

El run posterior y el historial
Cada push y cada merge de PR genera otro run; concurrency con cancel-in-progress puede
cancelar un run anterior de la misma rama ( conclusion: cancelled ), lo cual es normal. Lo que no
puede haber es un failure .
git log --oneline --graph --all -n 8
git status -sb

Verificaciones
#Qué compruebaCómo lo hace 1 healthz en verde curl /api/healthz 2Runner online GET
/admin/actions/runners con status=online 3 main tiene protección GET /branch_protections con
enable_push=false 4–5El push directo fue rechazado y no dejó commit git log origin/main..main
sin ese mensaje 6–8Existe el PR, está mergeado y restar llegó a main GET /pulls , "merged":true ,
grep "def restar" 9Al menos 2 runs de CI GET /actions/runs 10Ningún run falló y hay
éxitos conclusion sin failure y algún success 11 feature/resta es ancesto de main git merge-base
--is-ancestor 12 main tiene upstream git branch -vv 13–14Working tree limpio y sin marcadores
de conflicto --porcelain + grep 15–16El repo existe y reporta has_actions GET /repos/…
17askpass con permisos 700 stat -c %a

Errores frecuentes
1. run en failure con could not read Username for 'http://gitea:3000' . El builtin:checkout no
pudo inyectar credenciales: casi siempre es la imagen del job (labels del runner). Con git < 2.31
el checkout no puede autenticar el clone de un repo privado. Mantené la imagen oficial del runner

( docker.gitea.com/runner-images:ubuntu-latest ) y los labels de compose.yaml . 2. runner en idle
y los runs quedan queued . Levantá el stack: bash 04/scripts/00_setup_gitea_local.sh (es
idempotente). 3. 405 The PR is already merged . No es un error: el merge ya estaba hecho. Contálo
como éxito (idempotencia). 4. Parsear la respuesta del merge con json.load . Si el cuerpo
viene vacío, Python revienta. Usá -w '%{http_code}' o leé el estado del PR. 5. Not allowed to push
to protected branch main cuando no esperabas. La protección que creaste en este ejercicio
sigue activa para todos los laboratorios siguientes: publicá siempre por rama + PR. 6. Pegar el
token en un comando. Queda en el historial del shell; usá cabeceras con variables del runtime y
chmod 700 en el askpass.

devops-taskflow · módulo 01 · 06_integracion_pr_proteccion_y_actions

