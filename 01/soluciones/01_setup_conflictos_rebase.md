# Solución — `01_setup_conflictos_rebase.sh`

**Script generador:** `01/scripts/01_setup_conflictos_rebase.sh`
**Escenario creado en:** `/tmp/lab-git-taskflow`
**Tema:** resolver conflictos durante un `git rebase` e interactuar con `git rebase -i`.

---

## 1. Generar el escenario

```bash
bash 01/scripts/01_setup_conflictos_rebase.sh
cd /tmp/lab-git-taskflow
```

Estado resultante (esto es lo que el script deja armado):

```
*   7d1a2c3 (main) Merge branch 'feat/db-pool'
|\
| * b2e9f01 feat(db): agregar pool_size y max_overflow     ← rama feat/db-pool
| * a11c002 feat(db): configuracion inicial de conexion MariaDB
|/
* (main root) ...

fix/db-timeout se creó desde HEAD~1 (= a11c002, el commit inicial):
* c9f1e44 (fix/db-timeout) wip: commit basura para limpiar con rebase -i
* 8b3d55a fix(db): evitar conexiones muertas con pool_pre_ping
* a11c002 feat(db): configuracion inicial de conexion MariaDB     ← punto de divergencia
```

Verificalo:

```bash
git log --oneline --graph --all
git status            # rama: fix/db-timeout
```

**Por qué va a haber conflicto:** ambas ramas modificaron *la misma línea*
(`engine = create_engine(...)`) partiendo del mismo padre `a11c002`. Git no puede
unificarlas automáticamente.

---

## 2. Rebasear `fix/db-timeout` sobre `main`

```bash
git rebase main
```

Salida esperada (algo así):

```
Auto-merging database.py
CONFLICT (content): Merge conflict in database.py
error: could not apply 8b3d55a... fix(db): evitar conexiones muertas con pool_pre_ping
hint: Resolve all conflicts manually, mark them as resolved
hint: with "git add <file>" ...
```

### 2.1 — Mirar el conflicto

```bash
git status
git diff
```

`database.py` queda así (marcadores de conflicto):

```python
DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
<<<<<<< HEAD
engine = create_engine(DB_URL, pool_size=10, max_overflow=20)
=======
engine = create_engine(DB_URL, pool_recycle=3600, pool_pre_ping=True)
>>>>>>> 8b3d55a... fix(db): evitar conexiones muertas con pool_pre_ping
```

### 2.2 — Resolver: **conservar TODOS los parámetros**

> Consigna del ejercicio: no elegir un bando, unificar los dos juegos de parámetros.

`database.py` final (sin marcadores):

```python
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
```

Forma rápida y segura de quitar los marcadores a mano:

```bash
cd /tmp/lab-git-taskflow
cat > database.py <<'EOF'
import os
from sqlalchemy import create_engine

DB_URL = os.getenv("DATABASE_URL", "mysql+pymysql://taskuser:taskpass@mariadb:3306/taskflow")
engine = create_engine(DB_URL, pool_size=10, max_overflow=20, pool_recycle=3600, pool_pre_ping=True)
EOF

grep -n '<<<<<<<\|=======\|>>>>>>>' database.py || echo "OK: sin marcadores de conflicto"
```

### 2.3 — Continuar el rebase

```bash
git add database.py
git status            # debe decir: "all conflicts fixed but you are still merging" / unmerged paths: none
git rebase --continue
```

> Si se abre `$EDITOR` para confirmar el mensaje, guardá y salí (`:wq`).
> Si querés saltarte el editor: `GIT_EDITOR=true git rebase --continue`.

---

## 3. Eliminar el commit `wip:` con rebase interactivo

```bash
git rebase -i HEAD~2
```

Se abre el editor con:

```
pick 8b3d55a fix(db): evitar conexiones muertas con pool_pre_ping
pick c9f1e44 wip: commit basura para limpiar con rebase -i
```

Cambiá la palabra `pick` por `drop` (o `d`) en la línea del `wip:`:

```
pick 8b3d55a fix(db): evitar conexiones muertas con pool_pre_ping
drop c9f1e44 wip: commit basura para limpiar con rebase -i
```

Guardá y salí. Git sequestra ese commit en el reflog con un mensaje tipo:

```
Stopped at c9f1e44... wip: commit basura para limpiar con rebase -i
You can amend the change now with ...
```

**Si ya guardaste y no querés repetir**, salí del estado `rebase -i` con:

```bash
git rebase --abort        # vuelve a como estabas antes del rebase -i
# y repetí, ahora sin editor:
git rebase -i --exec 'true' HEAD~2   # alternativa
GIT_SEQUENCE_EDITOR="sed -i 's/^pick c9f1e44/drop c9f1e44/'" git rebase -i HEAD~2
```

---

## 4. Verificación final

```bash
git status                       # limpio, rama fix/db-timeout
git log --oneline --graph --all
git show HEAD --stat
grep -n 'pool_' database.py      # Debe mostrar los 4 parámetros juntos
```

Resultado esperado del historial:

```
* 3f7c9a1 (fix/db-timeout) fix(db): evitar conexiones muertas con pool_pre_ping
*   7d1a2c3 (main) Merge branch 'feat/db-pool'
|\
| * b2e9f01 feat(db): agregar pool_size y max_overflow
| * a11c002 feat(db): configuracion inicial de conexion MariaDB
|/
* a11c002 feat(db): configuracion inicial de conexion MariaDB
```

✔ Sin commit `wip:`.
✔ `database.py` contiene `pool_size`, `max_overflow`, `pool_recycle` y `pool_pre_ping`.

---

## 5. Errores comunes

| Error | Causa | Solución |
|---|---|---|
| `error: could not apply ...` y quedás colgado | El rebase pausó en el conflicto | Resolver → `git add` → `git rebase --continue` |
| `error: your local changes would be overwritten` | Stash o cambios sin commitear | `git stash && git rebase main && git stash pop` |
| Dejaste un marcador `<<<<<<<` y pasó el rebase | No limpiaste el archivo | `git checkout --conflict=merge -- database.py` y re-resolver |
| No encontrás el commit `wip` en el editor | Usaste `HEAD~1` | Usá `HEAD~2`; son 2 commits por delante del punto de ramificación |
| Querés deshacer todo | — | `git rebase --abort` |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 01/soluciones/01_setup_conflictos_rebase.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 01 01_setup_conflictos_rebase
```

## 6. Limpieza

```bash
cd /
rm -rf /tmp/lab-git-taskflow
```
