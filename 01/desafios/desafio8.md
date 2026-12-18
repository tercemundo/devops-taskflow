MÓDULO 01 · GIT MASTERY

08_rescate_reflog_y_hooks
Desafío · 08_rescate_reflog_y_hooks

Objetivo
Resolver el ejercicio 08_rescate_reflog_y_hooks del módulo 01. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-reflog

Consigna
1. El archivo 'health.py' desaparecio tras un 'git reset --hard HEAD~1'.
2. Usa 'git reflog' para encontrar el hash del commit perdido y recuperalo.
3. Crea un archivo '.env' con 'MARIADB_ROOT_PASSWORD=rootsecret' e intenta commitearlo.
4. Comprueba que el hook pre-commit bloquea el commit.
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Rescate con `git reflog`
### 2.1 — Encontrar el commit perdido
git reflog

Salida esperada:
1a2b3c4 HEAD@{0}: reset: moving to HEAD~1
9f8e7d6 HEAD@{1}: commit: feat(api): agregar endpoint health
a0b1c2d HEAD@{2}: commit (initial): ...

← ESTE

Clave: git reset --hard mueve el puntero de la rama, pero **no borra el objeto commit**. El
reflog (default 90 días) sigue apuntando a él con HEAD@{n} .
También sirve:
git fsck --lost-found
git fsck --dangling
git log HEAD@{1} --oneline

# lista commits colgantes en .git/lost-found/
# alternativa: muestra los mismos objetos

### 2.2 — Recuperar el archivo (3 formas, elegí una)
Opción A — restaurar el commit completo en main (recomendada):
git reset --hard HEAD@{1}
ls -la health.py
# ¡existe!
git log --oneline

Opción B — traerlo como commit nuevo sin tocar el resto:
git cherry-pick HEAD@{1}

Opción C — solo el archivo, sin commit:
git checkout HEAD@{1} -- health.py
git status
git commit -m "feat(api): recuperar endpoint health"

Verificación:
cat health.py
git log --oneline
# → 9f8e7d6 feat(api): agregar endpoint health
#
a0b1c2d chore(init): archivo base

El hook `pre-commit`
El script ya instaló .git/hooks/pre-commit (con permisos +x ). Revisalo:
cat .git/hooks/pre-commit
ls -l .git/hooks/pre-commit

# debe ser -rwxr-xr-x

Lógica del hook:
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

exit 1 en un hook aborta el commit. El hook no corre en git commit dentro de

un git commit -m de merge automático… corre siempre en pre-commit, pero no ante
git commit --no-verify .

Probar que el hook bloquea
### 4.1 — Intento 1: archivo .env
cd /tmp/lab-git-reflog
printf 'MARIADB_ROOT_PASSWORD=rootsecret\n' > .env
git add .env
git commit -m "chore: agregar .env"

Salida esperada (y el commit falla):
[ERROR HOOK] No esta permitido commitear archivos .env reales!

Comprobación:
echo "exit code del ultimo commit: $?"
# 1
git status
#
Changes to be committed: new file: .env
← sigue stageado, NO se commiteó
git log --oneline
# sin cambios

### 4.2 — Intento 2: solo la contraseña, otro archivo
git rm --cached .env
# saca el .env (su primer motivo)
echo "MARIADB_ROOT_PASSWORD=rootsecret" > docker-compose.local.yaml
git add docker-compose.local.yaml
git commit -m "chore: agregar compose local"

Salida esperada:
[ERROR HOOK] Secreto en texto plano detectado!

### 4.3 — Caso que SÍ debe pasar

git reset
git rm --cached .env 2>/dev/null || true
printf 'DB_HOST=mariadb\nAPP_PORT=8080\n' > .env
git add .env

⚠️ Ojo: el primer

grep del hook es ^\.env$ , así que cualquier .env (incluso sin secretos) queda
bloqueado. Es intencional: la consigna pide que .env jamás entre al repo. Para que este caso pase
usá otro nombre:
git rm --cached .env
printf 'DB_HOST=mariadb\nAPP_PORT=8080\n' > .env.example.local
git add .env.example.local
git commit -m "chore: ejemplo de env sin secretos"
# ✔ pasa el hook
git log --oneline

Verificación integral
git reflog | head -5
# muestra el reset y el commit rescatado
cat health.py
# recuperado
git log --oneline --graph
# historia completa
git config core.hooksPath
# vacío => usa .git/hooks por defecto
git ls-files --error-unmatch .env 2>&1 # debe fallar: .env no está trackeado

Notas de seguridad (buena práctica extra)
Agregá .env al seguimiento de ignorados: echo ".env" >> .gitignore
El hook vive en .git/hooks/ , no se commitea. Para compartirlo en el equipo:
git config core.hooksPath .githooks y versioná esa carpeta, o usá pre-commit (pre-

commit.com) o Husky.
Escape del hook (solo para emergencias legítimas): git commit --no-verify .
Para rotar secretos ya filtrados: cambiar la credencial y reescribir el histórico
( git filter-repo ), porque el hook solo previene, no limpia el pasado.

devops-taskflow · módulo 01 · 08_rescate_reflog_y_hooks

