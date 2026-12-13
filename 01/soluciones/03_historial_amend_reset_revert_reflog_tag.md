# Solución — `03_historial_amend_reset_revert_reflog_tag.sh`

**Script generador:** `01/scripts/03_historial_amend_reset_revert_reflog_tag.sh`
**Escenario creado en:** `/tmp/lab-git-03-historial/repo`
**Tema:** `git commit --amend`, `git restore`, los tres modos de `git reset`,
`git revert`, `git reflog` y etiquetas anotadas.

---

## 0. Generar el escenario

```bash
bash 01/scripts/03_historial_amend_reset_revert_reflog_tag.sh
cd /tmp/lab-git-03-historial/repo
git log --oneline
```

> **Regla de oro antes de tocar el historial:** si el commit ya fue pusheado y
> lo comparte alguien, **no lo reescribas**: usá `revert`. `amend`, `reset` y
> `rebase` reescriben hashes y rompen a los demás.

---

## 1. `git commit --amend`: arreglar el último commit

El escenario deja un `config.yml` fuera del último commit y un typo en el
mensaje (`puerro`).

```bash
git status -s
git add config.yml
git commit --amend --no-edit          # incorpora config.yml al mismo commit
git commit --amend -m "fix: valida puerto Gitea"   # corrige el mensaje
git log --oneline -3
```

- `--no-edit` = mantener el mensaje.
- **Ojo:** `--amend` cambia el hash. Si ya estaba pusheado, después necesitás
  `git push --force-with-lease` (lo ve en el ejercicio 12).

## 2. `git restore`: staging y árbol de trabajo

```bash
git add docs.md
git restore --staged docs.md     # baja del índice, la edición queda en disco
git status -s                    # " M docs.md"
git restore docs.md              # descarta la edición de verdad
git status -s                    # limpio
```

| Comando | Qué hace | ¿Borra trabajo? |
|---|---|---|
| `git restore --staged <f>` | deshace el `add` | no |
| `git restore <f>` | descarta la edición | **sí** |
| `git restore --source=HEAD~1 <f>` | trae una versión vieja | sobreescribe |

## 3. Los tres modos de `git reset`

Se practican en una rama desechable:

```bash
git switch -c practica-reset
echo uno > temporal.txt && git add temporal.txt && git commit -m "chore: temporal uno"
echo dos > temporal2.txt && git add temporal2.txt && git commit -m "chore: temporal dos"
```

| Comando | Rama (HEAD) | Index | Árbol de trabajo |
|---|---|---|---|
| `git reset --soft HEAD~1` | retrocede | **conserva** los cambios como staged | conserva |
| `git reset --mixed HEAD~1` (= `git reset HEAD~1`) | retrocede | limpia | conserva los archivos |
| `git reset --hard HEAD~1` | retrocede | limpia | **borra** los archivos |

```bash
git reset --soft HEAD~1 && git status -s     # "A  temporal2.txt"
git reset HEAD~1        && git status -s     # "?? temporal2.txt"
git add temporal.txt temporal2.txt && git commit -m "chore: reintenta"
echo basura >> temporal.txt
git reset --hard HEAD~1 && git status -s     # desaparece todo
git switch main
```

`--hard` es destructivo. Antes de usarlo: `git stash` o `git status`.

## 4. `git revert`: deshacer sin reescribir historia

`main` ya es la rama compartida: acá **no** se usa `reset`.

```bash
git log --oneline                    # ubicar el hash de "feat: cambia el puerto del servicio a 8080"
git revert --no-edit <hash>
grep "puerto =" server.js            # vuelve a 3000
git log --oneline -3                 # el último es "Revert \"feat: ...\""
```

`revert` agrega un commit nuevo que anula el anterior: el historial conserva lo
que pasó (auditable) y nadie se rompe al hacer `pull`.

## 5. `git reflog`: rescatar el trabajo "perdido"

```bash
echo "trabajo importante" > rescate.txt
git add rescate.txt && git commit -m "feat: trabajo que se va a perder"
git reset --hard HEAD~1              # adiós
git reflog -n 5                      # HEAD@{0} es donde estabas ahora
git reset --hard "HEAD@{1}"          # vuelta a la carga
ls rescate.txt && git log --oneline -2
```

El reflog guarda los movimientos de HEAD durante ~90 días. Es tu red de
seguridad para: `reset --hard` accidental, `commit --amend` equivocado o un
`rebase` mal hecho.

```bash
git reflog show main                 # el reflog de una rama concreta
```

## 6. Etiquetas: releases con nombre

```bash
git tag -a v1.0.0 -m "Primer release estable"
git tag -l "v1.*"
git cat-file -t v1.0.0               # "tag" = anotada; "commit" = liviana
git show v1.0.0 --stat
```

- **Anotada** (`-a`): tiene autor, fecha y mensaje; es la que se usa en
  releases.
- **Liviana** (`git tag v1.0.0`): sólo apunta al commit, sirve de referencia.
- Las etiquetas **no viajan** con un push normal: `git push origin v1.0.0`
  (o `--follow-tags`).

---

## Verificaciones

| # | Qué comprueba | Cómo lo hace |
|---|---|---|
| 1 | HEAD en `main` | `git symbolic-ref --short HEAD` |
| 2 | El typo `puerro` ya no está | `git log --format=%s` sin `puerro` |
| 3 | El mensaje corregido existe | `grep "^fix: valida puerto Gitea"` |
| 4–5 | `config.yml` trackeado **y** dentro del commit enmendado | `ls-files --error-unmatch` + `git show --name-only HEAD` |
| 6–7 | `docs.md` sin cambios pendientes y fuera del staging | `git diff --quiet` + `git diff --cached --name-only` vacío |
| 8 | Working tree limpio | `git status --porcelain` vacío |
| 9–11 | Existe el commit `Revert …` y `server.js` volvió a `3000` | `git log` + `grep` |
| 12–13 | `rescate.txt` trackeado y en disco | `ls-files --error-unmatch` |
| 14 | Los temporales ya no existen | `! [[ -e temporal.txt … ]]` |
| 15 | Existe `v1.0.0` | `git tag -l "v1.*"` |
| 16 | Es **anotada** | `git cat-file -t v1.0.0` = `tag` |
| 17 | Apunta a `main` | `rev-parse v1.0.0^{commit}` = `rev-parse main` |
| 18 | Mensaje del tag correcto | `%(contents:subject)` |

---

## Errores frecuentes

1. **`--amend` en un commit ya pusheado.** Rompe a los que hicieron `pull`.
   Usá `revert`, o `--force-with-lease` sólo si el equipo está avisado.
2. **`git reset --hard` sin mirar.** Perdés ediciones sin commitear. Mirá
   `git status` primero y recordá que el reflog te puede rescatar.
3. **`revert` de un merge.** Puede pedir `-m 1` (qué padre es el "principal").
   En este ejercicio el commit es lineal y no hace falta.
4. **Etiqueta liviana donde se esperaba anotada.** `git cat-file -t` devuelve
   `commit` en vez de `tag`: repetí con `-a`.
5. **Confundir `restore` con `clean`.** `restore` trabaja sobre archivos
   trackeados; los archivos sin trackear se borran con `git clean -fd`
   (cuidado: no hay reflog para ellos).

---

## Limpieza

```bash
bash 01/cleanup/03_historial_amend_reset_revert_reflog_tag.cleanup.sh
```
