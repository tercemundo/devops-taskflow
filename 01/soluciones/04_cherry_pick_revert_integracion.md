# Solución — `04_cherry_pick_revert_integracion.sh`

**Setup:** `01/scripts/04_cherry_pick_revert_integracion.sh`
**Respuesta ejecutable:** `01/soluciones/04_cherry_pick_revert_integracion.answers.sh`
**Cleanup:** `01/cleanup/04_cherry_pick_revert_integracion.cleanup.sh`
**Escenario:** `/tmp/lab-git-cherry/taskflow-ranking`
**Tema:** integración selectiva con `cherry-pick`, deshacer con `revert` y por qué
`reset --hard` es peligroso en una rama compartida.

---

## 1. Generar el escenario

```bash
bash 01/scripts/04_cherry_pick_revert_integracion.sh
cd /tmp/lab-git-cherry/taskflow-ranking
git log --oneline --graph --all
```

```
* 3f0a9c1 (HEAD -> main) feat: agregar notificador (incluye credencial por accidente)
| * e5b1d70 (fix/ranking) docs: agregar documentacion del ranking (todavia no va)
| * 8c4a210 fix(ranking): ponderar tareas por peso
|/
* 6d1f002 feat: motor de ranking base
```

Situación:
- `fix/ranking` tiene **2** commits, pero a `main` sólo interesa **el primero**.
- `main` tiene un commit con una **credencial hardcodeada** que hay que deshacer de
  forma pública (la rama ya se pudo haber compartido).

---

## 2. Paso 1 — `cherry-pick`: traer un commit puntual

```bash
FIX=$(git rev-list --reverse fix/ranking ^main | head -1)
echo "$FIX"        # 8c4a210 = 'fix(ranking): ponderar tareas por peso'
git cherry-pick "$FIX"
```

> `git rev-list --reverse fix/ranking ^main` = commits de `fix/ranking` que **no** están
> en `main`, del más viejo al más nuevo. `| head -1` toma sólo el primero (el fix).
> Alternativas: `git cherry-pick fix/ranking~1`, o seleccionar en `git log --oneline`
> y usar el SHA.

Verificación de que el de docs **no** vino:

```bash
ls docs 2>/dev/null || echo "docs no existe (correcto)"   # → correcto
git show --stat HEAD
git log --oneline -3
```

```
 a1b2c3d (HEAD -> main) fix(ranking): ponderar tareas por peso
 ...
 1 file changed, 3 insertions(+), 2 deletions(-)   # ranking.py, sin docs/
```

```bash
git diff main fix/ranking --stat
# → docs/ranking.md  (está en la rama y NO en main)  ← el diff real entre ambas
```

**Cuándo conviene `cherry-pick` vs `merge`:**
- *Merge*: integra **toda** la rama y conserva la relación (grafos cruzados).
- *Cherry-pick*: copia **un parche puntual** como commit nuevo (grafo recto). Ideal para
  llevar un fix a `main` sin arrastrar el resto, o a una rama de release.

---

## 3. Paso 2 — `revert`: deshacer sin reescribir historia

```bash
BAD=$(git log --format=%H --grep="notificador" -1)
git revert --no-edit "$BAD"
```

```
[main a9c8e44] Revert "feat: agregar notificador (incluye credencial por accidente)"
 1 file changed, 9 deletions(-)
```

### ¿Por qué `revert` y no `reset --hard`?

| | `git reset --hard <sha>` | `git revert <sha>` |
|---|---|---|
| Qué hace | **Mueve el puntero** de la rama: el commit deja de existir | Crea un **commit nuevo** que deshace los cambios |
| Historia | **Reescribe** el histórico | **Añade** al histórico |
| En una rama local sin compartir | ✅ correcto | ✅ también, pero de más |
| En `main` **ya pusheado** | ⚠️ obliga a `push --force` y rompe a los demás | ✅ seguro y estándar |
| Traza de auditoría | Se pierde | Se conserva (`Revert "..."`) |

Regla: **`revert` para lo publicado, `reset` sólo para lo local y descartado.**

Verificación:

```bash
ls notifier.py 2>/dev/null || echo "notifier.py eliminado del árbol ✓"
grep -R "ghp_" . --exclude-dir=.git || echo "sin token en el working tree ✓"
git log -p --oneline | grep -c ghp_   # > 0 : el token SIGUE en el historial
git log --oneline --graph --all
git status
```

---

## 4. El detalle importante: `revert` no borra secretos del historial

`git revert` saca el archivo del árbol actual, **pero el token sigue en cada commit
anterior**, accesible con `git log -p` y en cualquier clone anterior.

Cuando eso pasa en la realidad, hay que hacer **dos cosas**:

1. **Rotar la credencial** en el sistema emisor (GitHub: Settings → Developer settings →
   Tokens → Regenerate / revocar). Esto es lo que realmente neutraliza la fuga.
2. **Opcional:** limpiar el histórico con `git filter-repo` + `push --force` (coordinado
   con todo el equipo), si el repo es privado y el token no se usó nunca.

```bash
# revisar todo el histórico de un archivo
git log --oneline --follow -- notifier.py
git log -p --all | grep -n "ghp_"
```

---

## 5. Verificación final

```bash
bash 01/soluciones/04_cherry_pick_revert_integracion.answers.sh
```

Chequea: `ranking.py` con el fix de `peso`, commit de docs ausente de `main`,
`notifier.py` eliminado, commit `Revert` presente, `fix/ranking` intacta y working tree limpio.

```bash
git log --oneline --graph --all
git show --stat HEAD~1     # el cherry-pick
git show --stat HEAD        # el revert
```

---

## 6. Bonus: revertir un merge

Si hay que deshacer un merge que ya se integró:

```bash
git revert -m 1 <sha-del-merge>
```

`-m 1` = "mantené el lado del *parent 1* (la rama destino) y deshacé el lado 2".

> ⚠️ Rehacer el merge más adelante con `git merge` no va a retraer los cambios: hay que
> usar `git revert <sha-del-revert>` primero y recién ahí re-mergear.

---

## 7. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `error: commit is empty` en cherry-pick | Ya estaba aplicado | `git cherry-pick --skip` |
| Conflicto al cherry-pick | Cambios superpuestos | Resolver, `git add`, `git cherry-pick --continue` |
| Cherry-pickó la rama entera | Se usó el nombre de rama | Usá `SHA` puntual o `rama~1` |
| `revert` dejó el historial "al revés" | Se revirtió un merge sin `-m` | `git revert -m 1 <merge-sha>` |
| El token sigue apareciendo | `revert` no borra historial | Rotar credencial (+ `filter-repo` si aplica) |
| `git log --grep` no encuentra el commit | Texto parcial del mensaje | Usá `git log --oneline` y pasá el SHA a mano |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 01/soluciones/04_cherry_pick_revert_integracion.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 01 04_cherry_pick_revert_integracion
```

## 8. Limpieza

```bash
bash 01/cleanup/04_cherry_pick_revert_integracion.cleanup.sh
```
