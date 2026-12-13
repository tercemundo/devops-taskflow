# Solución — `04_ramas_merge_conflictos_stash_rebase.sh`

**Script generador:** `01/scripts/04_ramas_merge_conflictos_stash_rebase.sh`
**Escenario creado en:** `/tmp/lab-git-04-ramas/repo`
**Tema:** `git switch`, fast-forward vs three-way, conflictos de merge en 4
pasos, `git stash`, `git rebase`, `git cherry-pick`, `git branch -d/-D` y
`git clean`.

---

## 0. Generar el escenario

```bash
bash 01/scripts/04_ramas_merge_conflictos_stash_rebase.sh
cd /tmp/lab-git-04-ramas/repo
git status && git log --oneline
```

---

## 1. Ramas: crear, moverse y renombrar

```bash
git switch -c feature/login
echo 'const login = () => "ok";' > login.js
git add login.js && git commit -m "feat: agrega login"
git switch main
git branch -m feature/login feature/oauth     # renombra la rama ACTUAL
git branch -a
```

- `git switch -c` crea y cambia (más semántico que `git checkout`).
- `git switch -` vuelve a la anterior.
- Renombrar con `branch -m` sólo mueve la referencia: el historial no cambia.
- Convención: `feature/…`, `fix/…`, `chore/…` como prefijo del nombre.

## 2. Fast-forward: nada que fusionar

```bash
git switch -c feature/docs main
echo '## Changelog' >> README.md
git commit -am "docs: describe el flujo oauth"
git switch main && git merge feature/docs
git log --oneline --graph -n 6      # historial lineal, SIN commit de merge
```

Si `main` no avanzó desde que salió la rama, Git **sólo mueve el puntero**.
No hay commit de fusión ni "rastro" de que hubo una rama.

## 3. Three-way merge: las dos ramas avanzaron

```bash
git switch -c feature/api main
echo 'module.exports = {};' > api.js
git add api.js && git commit -m "feat: agrega api"
git switch main
echo 'v1.0.0' > CHANGELOG.md
git add CHANGELOG.md && git commit -m "docs: changelog v1.0.0"
git merge --no-ff feature/api -m "Merge branch 'feature/api'"
git log --oneline --graph -n 8      # aparece el commit de fusión
```

Git compara tres puntos (base común + las dos puntas). `--no-ff` fuerza el
commit de fusión aunque fuera posible hacer fast-forward: útil para que el
historial muestre **qué** se integró.

## 4. Conflicto real: el protocolo de 4 pasos

Las dos ramas insertan una ruta distinta en el **mismo lugar** de `routes.js`:

```bash
git switch -c feature/puerto main
# insertá '  "/puerto",' después de la línea '  "/",' en routes.js
git commit -am "feat: publica la ruta /puerto"
git switch main
git switch -c feature/salud main
# insertá '  "/salud",' en el mismo lugar de routes.js
git commit -am "feat: publica la ruta /salud"

git switch main
git merge feature/puerto            # entra por fast-forward (main no avanzó)
git merge feature/salud             # -> CONFLICTO
git status                          # "both modified: routes.js"
```

1. **Mirar**: `git status` y `git diff` — dónde está el bloque en conflicto.
2. **Decidir**: editar `routes.js` y quitar `<<<<<<<`, `=======`, `>>>>>>>`
   dejando el contenido final (acá: **ambas** rutas).
3. **Marcar**: `git add routes.js` (o `git rm` si se descarta).
4. **Cerrar**: `git commit --no-edit` para el merge, o `git merge --abort`
   para cancelar y volver al estado previo.

```bash
git merge --abort            # salir corriendo sin consecuencias
git merge feature/salud      # reintentar
# ... editar routes.js, dejar AMBAS rutas ...
git add routes.js && git commit --no-edit
git log --oneline --graph -n 8
```

## 5. `git stash`: guardar trabajo a medio hacer

```bash
echo 'edicion en curso' >> README.md
echo 'borrador' > borrador.txt
git stash -u                   # -u incluye archivos sin trackear
git status -s                  # limpio
git stash list
git stash pop                  # recupera y saca de la pila
git stash list                 # vacío

echo 'wip' >> README.md
git stash push -m "wip: descartable"
git stash drop                 # borra el de arriba de la pila
git restore README.md && rm -f borrador.txt
```

- `git stash push -m "…"` deja una nota para reconocerlo después.
- `git stash apply` recupera **sin** sacarlo de la pila.
- El stash **no es un backup**: con `git stash clear` se pierde.

## 6. `git rebase`: linealizar antes del PR

```bash
git switch -c feature/lint main
echo 'module.exports = {};' > lint.js
git add lint.js && git commit -m "feat: agrega lint"
echo '// reglas basicas' >> lint.js && git commit -am "feat: reglas de lint"
git switch main && echo 'v1.1.0' >> CHANGELOG.md && git commit -am "docs: changelog v1.1.0"
git switch feature/lint && git rebase main
git log --oneline --graph -n 8    # lineal, cero commits de merge
```

`rebase` **reescribe** los commits de la rama para apoyarlos arriba de `main`.
Resultado: historial lineal, PR fácil de revisar.

> **Nunca rebasees una rama que ya compartís** (p.ej. `main` o una rama
> publicada): cambia los hashes y rompe a los demás. Regla práctica: rebase
> sólo commits que no pusheaste.

Durante el rebase puede haber conflicto: se resuelve igual que en el merge
(editar → `git add` → `git rebase --continue`), y `git rebase --abort` cancela.

## 7. `cherry-pick`: traer un commit puntual

```bash
git switch main
git cherry-pick feature/lint~1     # sólo "feat: agrega lint"
git log --oneline -3
```

Útil cuando de una rama querés **un** fix y no todo el resto. El commit llega
con hash nuevo.

## 8. Mantenimiento

```bash
git branch -d feature/docs     # segura: sólo borra si está integrada
git branch -D feature/lint     # forzada: descarta trabajo no integrado
echo 'basura' > basura.tmp && mkdir -p cache
git clean -fd                  # borra archivos y dirs sin trackear
git branch -a && git status
```

`-d` vs `-D`: la primera protege contra pérdida de trabajo. `git clean -n`
(previa) muestra lo que se borraría.

---

## Verificaciones

| # | Qué comprueba | Cómo lo hace |
|---|---|---|
| 1–2 | En `main` y working tree limpio | `symbolic-ref` + `--porcelain` |
| 3 | Sin marcadores de conflicto en el repo | `grep -rq "<<<<<<<\|>>>>>>>"` |
| 4–5 | `routes.js` conserva **ambas** rutas | `grep` de `/puerto` y `/salud` |
| 6 | Existe el commit de fusión de `feature/api` | `git log --merges` |
| 7 | El fast-forward **no** dejó commit de merge | `git log --merges` sin `feature/docs` |
| 8–10 | `feature/oauth` existe, `feature/login` no, y `login.js` vive ahí | `show-ref` + `ls-tree` |
| 11–12 | `api.js` trackeado; `CHANGELOG` con `v1.0.0` y `v1.1.0` | `ls-files` + `grep` |
| 13–14 | Pila de stash vacía y sin ediciones residuales | `git stash list` / `git diff` |
| 15 | `lint.js` entró a `main` por cherry-pick | `ls-files --error-unmatch` |
| 16–17 | `feature/lint` y `feature/docs` ya no existen | `show-ref` falla |
| 18–19 | `git clean` borró `basura.tmp` y `cache/` | `[[ -e ]]` negado |

---

## Errores frecuentes

1. **Resolver el conflicto a medias.** Si queda un `<<<<<<<` en cualquier
   archivo, el commit se hace igual y el problema viaja. Verificá con
   `grep -rn "<<<<<<<" --exclude-dir=.git .`
2. **Hacer `git add` de todo el repo en un conflicto.** Podés commitear
   archivos ajenos que no estaban listos: agregá sólo el archivo en conflicto.
3. **Rebasear `main` o una rama publicada.** Rompe el historial compartido;
   usá `merge` o `revert`.
4. **`git branch -D` de una rama con trabajo sin integrar.** Mirá antes
   `git log main..feature/x` para ver qué se pierde.
5. **`git clean -fdx` sin mirar.** Borra también builds y `.env` sin trackear.
   Primero `git clean -n`.

---

## Limpieza

```bash
bash 01/cleanup/04_ramas_merge_conflictos_stash_rebase.cleanup.sh
```
