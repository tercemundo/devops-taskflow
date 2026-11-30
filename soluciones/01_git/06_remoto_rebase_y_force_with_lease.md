# Solución — `06_remoto_rebase_y_force_with_lease.sh`

**Setup:** `scripts/01_git/06_remoto_rebase_y_force_with_lease.sh`
**Respuesta ejecutable:** `soluciones/01_git/06_remoto_rebase_y_force_with_lease.answers.sh`
**Cleanup:** `cleanup/01_git/06_remoto_rebase_y_force_with_lease.cleanup.sh`
**Escenario:** `/tmp/lab-git-remote` (repo **bare** + clon `devA` + clon `devB`)
**Tema:** `git remote`, tracking de rama, push rechazado, `pull --rebase` con conflicto y
`--force-with-lease`.

> El "servidor" es un **repo bare local**: el lab funciona 100 % sin internet y reproduce
> exactamente la misma lógica que GitHub (GitHub no es más que un `git remote`).

---

## 1. Generar el escenario

```bash
bash scripts/01_git/06_remoto_rebase_y_force_with_lease.sh
cd /tmp/lab-git-remote/devB
```

```
project.git   ← origin (bare, hace de GitHub)
├── devA      ← clon de DevA (ya pusheó 2 commits)
└── devB      ← clon de DevB (queda 1 commit ATRÁS del remoto)
```

---

## 2. Paso 1 — estado de tracking de DevB

```bash
git remote -v
```

```
origin  /tmp/lab-git-remote/project.git (fetch)
origin  /tmp/lab-git-remote/project.git (push)
```

```bash
git fetch origin
git status -sb
```

```
## main...origin/main [behind 1]
```

```bash
git branch -vv
```

```
* main  6a1c2e9 [origin/main: behind 1] feat: version inicial del proyecto
```

Lectura de `[behind 1]`:
- `ahead N` → tenés N commits que el remoto **no** tiene.
- `behind N` → el remoto tiene N commits que **vos** no tenés.
- `ahead 1, behind 1` → **divergieron** (ahí viene el conflicto).

`<` = los que trajo el `fetch`, `>` = los que saldrían con `push`. También:

```bash
git rev-list --left-right --count HEAD...origin/main
# 0	1   → 0 propios, 1 del remoto
```

---

## 3. Paso 2 — el push rechazado

```bash
echo "Cambio de DevB." >> README.md
git commit -am "feat(devB): agregar seccion de DevB"
git push origin main
```

```
! [rejected]        main -> main (non-fast-forward)
error: failed to push some refs to '...'
hint: Updates were rejected because the tip of your current branch is behind
hint: its remote counterpart.
```

**Significado exacto:** tu `main` y la remota tienen ancestros en común pero **no podés
avanzar linealmente**: para pushear tendrías que *no* tener commits locales (pull) o
*re-escribir* tu historia (rebase/amend).

---

## 4. Paso 3 — `pull --rebase` y resolución del conflicto

```bash
git pull --rebase origin main
```

```
Auto-merging README.md
CONFLICT (content): Merge conflict in README.md
error: could not apply 6b8f111... feat(devB): agregar seccion de DevB
hint: Resolve all conflicts manually ...
```

El archivo queda:

```markdown
# taskflow
<<<<<<< HEAD
Cambio de DevA.
=======
Cambio de DevB.
>>>>>>> 6b8f111 (feat(devB): agregar seccion de DevB)
```

> En un **rebase**, `HEAD` es el lado que ya está recibiendo (lo del remoto / upstream) y
> el `>>>>>>>` es tu commit que se está reaplicando. Al revés que en un merge normal.

Resolución (conservando **ambos** cambios):

```markdown
# taskflow
Cambio de DevA.
Cambio de DevB.
```

```bash
git add README.md
GIT_EDITOR=true git rebase --continue
git push origin main
```

```
To /tmp/lab-git-remote/project.git
   6a1c2e9..c4e7a90  main -> main
```

```bash
git status -sb     # ## main...origin/main   (sin adelanto/diferencia)
```

### `--no-rebase` (la alternativa)

```bash
git pull --no-rebase origin main     # merge commit
```

| | `pull --rebase` | `pull --no-rebase` |
|---|---|---|
| Historia | lineal | merge commits |
| Reescribe tus commits | sí (aplica los tuyos encima) | no |
| Riesgo en ramas compartidas | tus SHAs cambian | seguro |
| Uso típico | rama propia / integrar lo del remoto | ramas compartidas con historial ya publicado |

---

## 5. Paso 4 — `--force-with-lease`

```bash
git commit --amend --no-edit       # reescribís tu último commit
git push origin main               # → ! [rejected] otra vez
```

Ahora **tenés que reescribir** lo que ya subió:

```bash
git push --force-with-lease origin main     # ✅ seguro
# git push --force origin main              # ❌ inseguro, sólo si sabés que nadie más trabajó
```

| | `--force` (`-f`) | `--force-with-lease` |
|---|---|---|
| Qué hace | Pisa la remota con tu historia **sin preguntar** | Pisa **sólo si** la remota sigue en el estado que vos tenías cacheado (`FETCH_HEAD`) |
| Si alguien pusheó en el medio | ⚠️ **destruye** sus commits | ❌ **rechaza** tu push (te avisa) |
| Equipo | peligroso | el estándar recomendado |
| Alias | `git push --force-if-includes` aún más estricto | — |

También se puede proteger la rama en GitHub (Settings → Branches → Require a pull
request before merging + desactivar force push), que es la protección real en equipo.

```bash
git config push.default simple     # comportamiento por defecto moderno
git branch -vv                     # mirá el upstream configurado
```

---

## 6. Paso 5 — tracking

```bash
git branch --set-upstream-to=origin/main main      # cómo se arregla el error de "no tracking"
git push -u origin main                            # crea el upstream al pushear (forma recomendada)
git branch -vv
git config --get-regexp '^branch\.main\.'          # remote= / merge=
```

```
branch.main.remote=origin
branch.main.merge=refs/heads/main
```

> Para clonar ya con tracking: `git clone -b main git@github.com:org/repo.git`
> (o `git clone --origin origin` y después `push -u` la primera vez).

---

## 7. Verificación final

```bash
bash soluciones/01_git/06_remoto_rebase_y_force_with_lease.answers.sh
```

Chequea: ambas líneas en `README.md`, sin marcadores de conflicto, upstream configurado,
`devB` sin `behind`, working tree limpio y **ambos** cambios presentes en el remoto.

```bash
git log --oneline --graph --all
git -C /tmp/lab-git-remote/devA fetch origin && git -C /tmp/lab-git-remote/devA status -sb
# → [behind 1]: DevA quedó atrás porque DevB reescribió con --force-with-lease
```

---

## 8. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `There is no tracking information for the current branch` | Sin upstream | `git branch --set-upstream-to=origin/main main` o `git push -u origin main` |
| `non-fast-forward` | Divergieron | `git pull --rebase` y resolver, o `--force` si estás seguro |
| `stale average time`/`fetch first` | Cache local viejo | `git fetch` y volvé a intentar |
| `! [rejected] (non-fast-forward) (fetch first)` con `--force` | Hay commits remotos | Usá `--force-with-lease` y revisá `git log origin/main` |
| `refusing to merge unrelated histories` | Repos con historias separadas | `git pull --allow-unrelated-histories` (o rebase) |
| `error: cannot lock ref` | Operación git concurrente | Esperar / borrar `.git/index.lock` sólo si no hay proceso corriendo |
| El push subió la rama equivocada | `push.default` / rama mal seteada | `git push origin HEAD:main` o revisar `git branch -vv` |

---

## 9. Limpieza

```bash
bash cleanup/01_git/06_remoto_rebase_y_force_with_lease.cleanup.sh
```

Aborta rebase/merge pendientes en ambos clones y borra `/tmp/lab-git-remote`
(repo bare + 2 clones). **No toca GitHub**: todo es local.
