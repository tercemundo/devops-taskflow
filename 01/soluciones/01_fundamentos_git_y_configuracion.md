# Solución — `01_fundamentos_git_y_configuracion.sh`

**Script generador:** `01/scripts/01_fundamentos_git_y_configuracion.sh`
**Escenario creado en:** `/tmp/lab-git-01-fundamentos`
**Tema:** qué es Git, el modelo distribuido, instalación/versión, identidad, alias, `git status`, `git diff` sin commits y el árbol de trabajo.

> **Este es el primer ejercicio del módulo.** No se usa ningún servidor remoto:
> todo pasa en un HOME aislado para que `git config --global` no toque tu
> configuración real. Gitea recién aparece en el ejercicio 05.

---

## 0. Generar el escenario

```bash
bash 01/scripts/01_fundamentos_git_y_configuracion.sh
```

Deja:

```
/tmp/lab-git-01-fundamentos/
├── home/     HOME aislado, vacío (sin .gitconfig)
└── equipo/   README.md + notas.txt + src/, SIN git init
```

Entrá al escenario con el HOME aislado:

```bash
cd /tmp/lab-git-01-fundamentos/equipo
export HOME=/tmp/lab-git-01-fundamentos/home
git config --global user.name "Ada Lovelace"
git config --global user.email "ada@taskflow.local"
```

Comprobá que la configuración global vive en el HOME del lab:

```bash
git config --global --list
cat "$HOME/.gitconfig"
```

---

## 1. Qué es Git y por qué no necesita un servidor

Git es un **sistema de control de versiones distribuido**: cada copia del
proyecto es un repositorio completo, con todo el historial. Por eso:

- podés committear en el avión y sincronizar después;
- dos personas pueden trabajar en paralelo y reconciliar el historial luego;
- **Gitea (o GitHub) es un punto de encuentro**, no el cerebro: sin él, Git
  sigue funcionando.

Las tres áreas de trabajo que van a usar todo el curso:

| Área | Qué guarda | Comandos típicos |
|---|---|---|
| Árbol de trabajo | tus archivos editados | `ls`, `cat`, tu editor |
| Staging (index) | lo que va a entrar en el próximo commit | `git add`, `git restore --staged` |
| Repositorio | el historial confirmado | `git commit`, `git log`, `git show` |

`git status` es la brújula: decile dónde está cada archivo respecto de HEAD y
de la rama actual.

---

## 2. Instalación y versión

```bash
git --version        # p.ej. git version 2.43.0
```

Si falta:

```bash
sudo apt-get install -y git
```

La identidad no es opcional: Git la incrusta en cada commit.

```bash
git config --global user.name  "Ada Lovelace"
git config --global user.email "ada@taskflow.local"
git config --global --list
```

> Con `HOME` apuntando al directorio del lab, ese `--global` escribe en
> `/tmp/lab-git-01-fundamentos/home/.gitconfig` y **no** en tu `~/.gitconfig`.

## 3. Alias y salida legible

```bash
git config --global alias.st status
git config --global alias.lg "log --oneline --graph --decorate -n 10"
git config --global alias.tree "log --oneline --graph --decorate --all"

git st
git lg
```

## 4. Inicializar el repositorio

```bash
cd /tmp/lab-git-01-fundamentos/equipo
git init
ls -la .git/
git status
```

`.git/` es **todo** el repositorio: si lo borrás, perdés el historial. Los
archivos del proyecto siguen en el árbol de trabajo.

## 5. Primer commit

```bash
git add README.md notas.txt
git status -s
git commit -m "docs: agregar README y notas del equipo"
git log --oneline --graph --decorate
```

## 6. Diff antes y después de commitear

```bash
echo "- pedir credenciales de Gitea antes del viernes" >> notas.txt
git status -s                 #  M notas.txt   (modificado, sin staging)
git diff                      # diff contra el índice
git diff --stat

git add notas.txt
git diff --staged --stat      # ya está en staging
git commit -m "docs(notas): anotar pedido de credenciales"
git status -s                 # vacío
```

## 7. Configuración local del repo (leerla y usarla)

```bash
git config user.name
git config --local --list
git config --get user.email
```

- `--global` → para todo el usuario (tu HOME).
- `--local` → sólo este repo (`.git/config`), tiene prioridad.
- `--system` → de la máquina, rara vez se toca.

## 8. Estado limpio y `.git/` revisado

```bash
git status                     # "nothing to commit, working tree clean"
git ls-files                   # lo que Git versiona
ls .git/
```

---

## Verificaciones

| # | Qué comprueba | Cómo lo hace |
|---|---|---|
| 1 | `git --version` responde | `git --version` |
| 2 | Identidad global escrita en el HOME aislado | `git config --global user.name` ≠ vacío |
| 3 | `.git` existe y `status` está limpio | `test -d .git` + `git status --porcelain` vacío |
| 4 | Hay al menos 2 commits | `git rev-list --count HEAD` ≥ 2 |
| 5 | El alias `tree` responde | `git config --get alias.tree` |
| 6 | Hay un diff pendiente en el árbol de trabajo | `git status --porcelain` no vacío |
| 7 | Ese diff no está en staging ni en el repo | `git diff --cached --quiet` + `git diff HEAD --quiet` |
| 8 | El repo tiene `user.name` en `--local` o `--global` | `git config --get user.name` |

---

## Errores frecuentes

1. **Configuró la identidad con el HOME real.** Si antes no hiciste
   `export HOME=/tmp/lab-git-01-fundamentos/home`, escribiste en tu
   `~/.gitconfig`. Verificá con `echo $HOME`.
2. **`git commit` falla con "Please tell me who you are".** Falta
   `user.email`; Git exige nombre **y** correo.
3. **`git status` sigue con archivos en rojo después de `add`.** Mirá el
   primer columna de `git status -s`: `M ` es staging, ` M` es árbol de
   trabajo. El diff de staging se ve con `git diff --staged`.
4. **`git init` en el directorio equivocado.** Fijate con `pwd` antes:
   el `.git` debe quedar en `/tmp/lab-git-01-fundamentos/equipo/.git`.

---

## Limpieza

```bash
bash 01/cleanup/01_fundamentos_git_y_configuracion.cleanup.sh
```

Borra `/tmp/lab-git-01-fundamentos` (el escenario y el HOME aislado).
