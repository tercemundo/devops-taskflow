# Solución — `02_rescate_reflog_y_hooks.sh`

**Script generador:** `01/scripts/02_rescate_reflog_y_hooks.sh`
**Escenario creado en:** `/tmp/lab-git-reflog`
**Tema:** recuperar commits perdidos con `git reflog` y bloquear secretos con un hook `pre-commit`.

---

## 1. Generar el escenario

```bash
bash 01/scripts/02_rescate_reflog_y_hooks.sh
cd /tmp/lab-git-reflog
```

Verificá el "desastre":

```bash
ls -la health.py        # NO existe
git log --oneline       # solo 1 commit: chore(init): archivo base
git status              # limpia
```

---

## 2. Rescate con `git reflog`

### 2.1 — Encontrar el commit perdido

```bash
git reflog
```

Salida esperada:

```
1a2b3c4 HEAD@{0}: reset: moving to HEAD~1
9f8e7d6 HEAD@{1}: commit: feat(api): agregar endpoint health     ← ESTE
a0b1c2d HEAD@{2}: commit (initial): ...
```

**Clave:** `git reset --hard` mueve el puntero de la rama, pero **no borra el objeto
commit**. El reflog (default 90 días) sigue apuntando a él con `HEAD@{n}`.

También sirve:

```bash
git fsck --lost-found                # lista commits colgantes en .git/lost-found/
git fsck --dangling                  # alternativa: muestra los mismos objetos
git log HEAD@{1} --oneline
```

### 2.2 — Recuperar el archivo (3 formas, elegí una)

**Opción A — restaurar el commit completo en `main` (recomendada):**

```bash
git reset --hard HEAD@{1}
ls -la health.py        # ¡existe!
git log --oneline
```

**Opción B — traerlo como commit nuevo sin tocar el resto:**

```bash
git cherry-pick HEAD@{1}
```

**Opción C — solo el archivo, sin commit:**

```bash
git checkout HEAD@{1} -- health.py
git status
git commit -m "feat(api): recuperar endpoint health"
```

Verificación:

```bash
cat health.py
git log --oneline
# → 9f8e7d6 feat(api): agregar endpoint health
#   a0b1c2d chore(init): archivo base
```

---

## 3. El hook `pre-commit`

El script ya instaló `.git/hooks/pre-commit` (con permisos `+x`). Revisalo:

```bash
cat .git/hooks/pre-commit
ls -l .git/hooks/pre-commit     # debe ser -rwxr-xr-x
```

Lógica del hook:

```bash
#!/usr/bin/env bash
# 1) prohíbe stagear un archivo .env
if git diff --cached --name-only | grep -E '^\.env$'; then
  echo "[ERROR HOOK] No esta permitido commitear archivos .env reales!"
  exit 1
fi
# 2) prohíbe el literal de la contraseña root de MariaDB en el diff
if git diff --cached | grep -iE 'MARIADB_ROOT_PASSWORD=rootsecret'; then
  echo "[ERROR HOOK] Secreto en texto plano detectado!"
  exit 1
fi
```

> `exit 1` en un hook **aborta el commit**. El hook no corre en `git commit` dentro de
> un `git commit -m` de merge automático… corre siempre en pre-commit, pero **no** ante
> `git commit --no-verify`.

---

## 4. Probar que el hook bloquea

### 4.1 — Intento 1: archivo `.env`

```bash
cd /tmp/lab-git-reflog
printf 'MARIADB_ROOT_PASSWORD=rootsecret\n' > .env
git add .env
git commit -m "chore: agregar .env"
```

Salida esperada (y el commit **falla**):

```
[ERROR HOOK] No esta permitido commitear archivos .env reales!
```

Comprobación:

```bash
echo "exit code del ultimo commit: $?"     # 1
git status
#   Changes to be committed: new file: .env    ← sigue stageado, NO se commiteó
git log --oneline                           # sin cambios
```

### 4.2 — Intento 2: solo la contraseña, otro archivo

```bash
git rm --cached .env                        # saca el .env (su primer motivo)
echo "MARIADB_ROOT_PASSWORD=rootsecret" > docker-compose.local.yaml
git add docker-compose.local.yaml
git commit -m "chore: agregar compose local"
```

Salida esperada:

```
[ERROR HOOK] Secreto en texto plano detectado!
```

### 4.3 — Caso que SÍ debe pasar

```bash
git reset
git rm --cached .env 2>/dev/null || true
printf 'DB_HOST=mariadb\nAPP_PORT=8080\n' > .env
git add .env
```

⚠️ **Ojo:** el primer `grep` del hook es `^\.env$`, así que *cualquier* `.env` (incluso
sin secretos) queda bloqueado. Es intencional: la consigna pide que `.env` jamás entre
al repo. Para que este caso pase usá otro nombre:

```bash
git rm --cached .env
printf 'DB_HOST=mariadb\nAPP_PORT=8080\n' > .env.example.local
git add .env.example.local
git commit -m "chore: ejemplo de env sin secretos"   # ✔ pasa el hook
git log --oneline
```

---

## 5. Verificación integral

```bash
git reflog | head -5                  # muestra el reset y el commit rescatado
cat health.py                         # recuperado
git log --oneline --graph             # historia completa
git config core.hooksPath             # vacío => usa .git/hooks por defecto
git ls-files --error-unmatch .env 2>&1 # debe fallar: .env no está trackeado
```

---

## 6. Notas de seguridad (buena práctica extra)

- Agregá `.env` al seguimiento de ignorados: `echo ".env" >> .gitignore`
- El hook vive en `.git/hooks/`, **no se commitea**. Para compartirlo en el equipo:
  `git config core.hooksPath .githooks` y versioná esa carpeta, o usá **pre-commit**
  (pre-commit.com) o **Husky**.
- Escape del hook (solo para emergencias legítimas): `git commit --no-verify`.
- Para rotar secretos ya filtrados: cambiar la credencial **y** reescribir el histórico
  (`git filter-repo`), porque el hook solo previene, no limpia el pasado.

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 01/soluciones/02_rescate_reflog_y_hooks.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 01 02_rescate_reflog_y_hooks
```

## 7. Limpieza

```bash
cd /
rm -rf /tmp/lab-git-reflog
```
