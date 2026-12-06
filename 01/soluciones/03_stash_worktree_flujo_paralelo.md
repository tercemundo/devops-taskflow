# Solución — `03_stash_worktree_flujo_paralelo.sh`

**Setup:** `01/scripts/03_stash_worktree_flujo_paralelo.sh`
**Respuesta ejecutable:** `01/soluciones/03_stash_worktree_flujo_paralelo.answers.sh`
**Cleanup:** `01/cleanup/03_stash_worktree_flujo_paralelo.cleanup.sh`
**Escenario:** `/tmp/lab-git-stash/taskflow-web`
**Tema:** `git stash` (incl. no trackeados), recuperación de trabajo en curso y `git worktree`.

---

## 1. Generar el escenario

```bash
bash 01/scripts/03_stash_worktree_flujo_paralelo.sh
cd /tmp/lab-git-stash/taskflow-web
```

Estado inicial (con `git status -s`):

```
 M app.py
?? config.local.yaml
```

**El problema del ejercicio:** tenés trabajo sin commitear en `feature/nuevo-dashboard`,
pero necesitás (a) arreglar un bug en `main` y (b) preparar `release/v1`, todo **sin
perder lo que estás haciendo y sin duplicar el repositorio**.

---

## 2. Paso 1 — guardar el trabajo con `stash`

```bash
git stash push -u -m "wip: dashboard en curso"
```

```
Saved working directory and index state On feature/nuevo-dashboard: wip: dashboard en curso
```

Verificación:

```bash
git status -s        # vacío
git stash list
stash@{0}: On feature/nuevo-dashboard: wip: dashboard en curso
```

> ⚠️ **El `-u` es lo importante**: sin él, `config.local.yaml` (nunca trackeado)
> **no** entra al stash y queda tirado en el directorio. Comprobalo: `git stash push -m "x"`
> y mirá que el `??` sigue ahí.

Inspeccionar sin restaurar:

```bash
git stash show -p stash@{0}      # diff completo de lo guardado
git stash show --stat            # resumen de archivos
```

Otros usos:

```bash
git stash -u                     # atajo de push -u
git stash pop                    # recupera Y borra de la lista
git stash apply stash@{0}        # recupera sin quitarlo (para varios usos)
git stash drop stash@{0}         # borra uno puntual
git stash clear                  # borra todos (¡cuidado, no se recupera fácil!)
```

---

## 3. Paso 2 — arreglar el bug en `main`

Con el working tree limpio, cambiar de rama es seguro:

```bash
git switch main
git switch -c hotfix/promedio
```

Corregir `stats.py` (el bug: dividía por `len + 1`):

```bash
sed -i 's/len(valores) + 1/len(valores)/' stats.py
git diff
git commit -am "fix(stats): corregir division del promedio"
```

Merge con `--no-ff` (la consigna pide el merge explícito):

```bash
git switch main
git merge --no-ff hotfix/promedio -m "Merge branch hotfix/promedio"
```

Verificar la corrección:

```bash
python3 -c 'from stats import promedio; print(promedio([10,20,30]))'   # → 20.0
```

---

## 4. Paso 3 — recuperar el trabajo en curso

```bash
git switch feature/nuevo-dashboard
git stash pop
```

```
On branch feature/nuevo-dashboard
Dropped stash@{0} (xxx)
```

```bash
git status -s      # M app.py   ?? config.local.yaml  ← volvió todo
git diff           # el WIP del dashboard sigue ahí
grep -n "def dashboard" app.py
```

---

## 5. Paso 4 — `git worktree` para trabajar en dos ramas en paralelo

Problema: querés editar `release/v1` pero `feature/nuevo-dashboard` está a medias.

```bash
git worktree add -b release/v1 /tmp/lab-git-stash/release-v1 main
```

```
Preparing worktree (new branch 'release/v1')
HEAD is now at ... feat: version inicial de taskflow-web (con bug en stats)
```

Trabajá desde **otro directorio**, con el **mismo** repo (misma historia, mismos objetos):

```bash
cd /tmp/lab-git-stash/release-v1
printf '## Cambios de release\n- fix de promedio incluido\n' >> README.md
git commit -am "docs(release): notas de la version v1"
```

Volvé al repo original:

```bash
cd /tmp/lab-git-stash/taskflow-web
git worktree list
```

```
/tmp/lab-git-stash/taskflow-web  7c1d4e2 [feature/nuevo-dashboard]
/tmp/lab-git-stash/release-v1    9a2b3c4 [release/v1]
```

```bash
git branch -vv          # las dos ramas aparecen, cada una con su worktree
git switch release/v1    # ✅ ahora sí se puede: no está checkouteada en ningún lado
git switch feature/nuevo-dashboard
```

> **Por qué no se puede checkoutar una rama ya checkouteada:** git lo prohíbe para evitar
> que dos working trees se pisen. `git worktree` es exactamente la solución a eso
> (a diferencia de `git clone`, **no** duplica la historia ni los objetos).

---

## 6. Verificación final (lo que hace el `answers.sh`)

```bash
bash 01/soluciones/03_stash_worktree_flujo_paralelo.answers.sh
```

Chequea: stash vacío, `dashboard` en `app.py`, `config.local.yaml` restaurado, `stats.py`
sin el `+1`, merge en `main`, worktree `release/v1` con su commit, ramas intactas.

```bash
git stash list                          # vacío
git log --oneline --graph --all
git worktree list
python3 -c 'from stats import promedio; assert promedio([10,20,30])==20; print("tests OK")'
```

---

## 7. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| El archivo `??` no se guardó en el stash | Falta `-u` | `git stash push -u -m "msg"` |
| `git switch` no cambia por cambios sucios | Hay trabajo sin guardar | `git stash push -u` primero |
| `fatal: .git file points nowhere` | Borraste un directorio con `rm -rf` | `git worktree prune` |
| `fatal: 'release/v1' is already checked out at...` | Ya está en uso en otro worktree | Usá otro nombre o `git worktree remove` |
| `git stash pop` → conflicto | main cambió los mismos archivos | Resolvé y `git add`, el stash ya se borró de la lista |
| Borré un stash por error | `stash drop/clear` | Sólo queda en `.git/logs/refs/stash`; atención antes de `clear` |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 01/soluciones/03_stash_worktree_flujo_paralelo.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 01 03_stash_worktree_flujo_paralelo
```

## 8. Limpieza

```bash
bash 01/cleanup/03_stash_worktree_flujo_paralelo.cleanup.sh
```

Sale del estado, quita el worktree (`git worktree remove --force` + `prune`), limpia
stashes y borra `/tmp/lab-git-stash`.
