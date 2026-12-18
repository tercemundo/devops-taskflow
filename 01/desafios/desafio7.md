MÓDULO 01 · GIT MASTERY

07_setup_conflictos_rebase
Desafío · 07_setup_conflictos_rebase

Objetivo
Resolver el ejercicio 07_setup_conflictos_rebase del módulo 01. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-taskflow

Consigna
1. Entra en /tmp/lab-git-taskflow
2. Ejecuta 'git rebase main' desde la rama 'fix/db-timeout'.
3. Resuelve el conflicto conservando TODOS los parametros de create_engine.
4. Usa 'git rebase -i HEAD~2' para eliminar (drop) el commit 'wip:'.
5. Verifica el historial limpio con: git log --oneline --graph --all
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Rebasear `fix/db-timeout` sobre `main`
git rebase main

Salida esperada (algo así):
Auto-merging database.py
CONFLICT (content): Merge conflict in database.py
error: could not apply 8b3d55a... fix(db): evitar conexiones muertas con pool_pre_ping
hint: Resolve all conflicts manually, mark them as resolved
hint: with "git add <file>" ...

### 2.1 — Mirar el conflicto
git status
git diff

database.py queda así (marcadores de conflicto):
DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
<<<<<<< HEAD
engine = create_engine(DB_URL, pool_size=10, max_overflow=20)
=======
engine = create_engine(DB_URL, pool_recycle=3600, pool_pre_ping=True)
>>>>>>> 8b3d55a... fix(db): evitar conexiones muertas con pool_pre_ping

### 2.2 — Resolver: conservar TODOS los parámetros
Consigna del ejercicio: no elegir un bando, unificar los dos juegos de parámetros.
database.py final (sin marcadores):
import os
from sqlalchemy import create_engine
DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(
DB_URL,
pool_size=10,
max_overflow=20,
pool_recycle=3600,
pool_pre_ping=True,
)

Forma rápida y segura de quitar los marcadores a mano:

cd /tmp/lab-git-taskflow
cat > database.py <<'EOF'
import os
from sqlalchemy import create_engine
DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(DB_URL, pool_size=10, max_overflow=20, pool_recycle=3600,
pool_pre_ping=True)
EOF
grep -n '<<<<<<<\|=======\|>>>>>>>' database.py || echo "OK: sin marcadores de conflicto"

### 2.3 — Continuar el rebase
git add database.py
git status
# debe decir: "all conflicts fixed but you are still merging" / unmerged
paths: none
git rebase --continue

Si se abre $EDITOR para confirmar el mensaje, guardá y salí ( :wq ).
Si querés saltarte el editor: GIT_EDITOR=true git rebase --continue .

Eliminar el commit `wip:` con rebase interactivo
git rebase -i HEAD~2

Se abre el editor con:
pick 8b3d55a fix(db): evitar conexiones muertas con pool_pre_ping
pick c9f1e44 wip: commit basura para limpiar con rebase -i

Cambiá la palabra pick por drop (o d ) en la línea del wip: :
pick 8b3d55a fix(db): evitar conexiones muertas con pool_pre_ping
drop c9f1e44 wip: commit basura para limpiar con rebase -i

Guardá y salí. Git sequestra ese commit en el reflog con un mensaje tipo:
Stopped at c9f1e44... wip: commit basura para limpiar con rebase -i
You can amend the change now with ...

Si ya guardaste y no querés repetir, salí del estado rebase -i con:
git rebase --abort
# vuelve a como estabas antes del rebase -i
# y repetí, ahora sin editor:
git rebase -i --exec 'true' HEAD~2
# alternativa
GIT_SEQUENCE_EDITOR="sed -i 's/^pick c9f1e44/drop c9f1e44/'" git rebase -i HEAD~2

Verificación final
git status
git log --oneline --graph --all
git show HEAD --stat
grep -n 'pool_' database.py

# limpio, rama fix/db-timeout

# Debe mostrar los 4 parámetros juntos

Resultado esperado del historial:
* 3f7c9a1 (fix/db-timeout) fix(db): evitar conexiones muertas con pool_pre_ping
*
7d1a2c3 (main) Merge branch 'feat/db-pool'
|\
| * b2e9f01 feat(db): agregar pool_size y max_overflow
| * a11c002 feat(db): configuracion inicial de conexion MariaDB
|/
* a11c002 feat(db): configuracion inicial de conexion MariaDB

✔ Sin commit wip: . ✔ database.py contiene pool_size , max_overflow , pool_recycle y
pool_pre_ping .

Errores comunes
ErrorCausaSolución error: could not apply ... y quedás colgadoEl rebase pausó en el
conflictoResolver → git add → git rebase --continue error: your local changes would be
overwritten Stash o cambios sin commitear git stash && git rebase main && git stash pop Dejaste
un marcador <<<<<<< y pasó el rebaseNo limpiaste el archivo git checkout --conflict=merge -database.py y re-resolver No encontrás el commit wip en el editorUsaste HEAD~1 Usá HEAD~2 ; son 2
commits por delante del punto de ramificación Querés deshacer todo— git rebase --abort

devops-taskflow · módulo 01 · 07_setup_conflictos_rebase

