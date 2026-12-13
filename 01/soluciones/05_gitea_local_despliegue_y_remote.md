# Solución — `05_gitea_local_despliegue_y_remote.sh`

**Script generador:** `01/scripts/05_gitea_local_despliegue_y_remote.sh`
**Escenario creado en:** `/tmp/lab-git-05-gitea/`
**Tema:** el servidor Gitea del curso, autenticación por token y por SSH,
`git remote`, `git push/fetch/pull`, tags en el remoto, `fetch --prune` y el
mismo flujo por SSH.

**Repo del lab:** `taskflow/mi-app-gitea-01` en `http://localhost:3000`
(publicado en `127.0.0.1:3000`, SSH en `127.0.0.1:2222`).

---

## 0. Generar el escenario

```bash
bash 01/scripts/05_gitea_local_despliegue_y_remote.sh
ls -R /tmp/lab-git-05-gitea | head -30
```

Deja:

```
/tmp/lab-git-05-gitea/
├── proyecto/     repo local con 1 commit, SIN remoto todavía
├── clave/        par ed25519 (id_ed25519 / .pub) para SSH contra Gitea
├── askpass.sh    helper que pasa credenciales a git SIN imprimirlas
└── known_hosts   hosts conocidos aislados del lab
```

En Gitea ya existe el repo `taskflow/mi-app-gitea-01` (creado por API con
`auto_init: false`).

> **Nunca** imprimas ni commitees tokens o contraseñas. El ejercicio los lee
> del runtime (`gitea-runtime/gitea.env`, permisos `0600`) y los pasa por
> `GIT_ASKPASS` / cabeceras `Authorization`, sin mostrarlos.

## 1. El stack está vivo

```bash
curl -fsS http://localhost:3000/api/healthz
curl -fsS http://localhost:3000/api/v1/version
docker ps --filter name=taskflow-gitea --format '{{.Names}}  {{.Status}}'
```

Si no está levantado, el setup lo levanta con
`04/scripts/00_setup_gitea_local.sh` (también levanta el runner de Actions).

## 2. Autenticación: token y clave SSH

```bash
# el token sale del runtime; no se imprime jamás
curl -fsS -H "Authorization: token $GITEA_TOKEN" http://localhost:3000/api/v1/user

# registrar la clave pública (el .pub sí es público)
curl -fsS -X POST http://localhost:3000/api/v1/user/keys \
  -H "Authorization: token $GITEA_TOKEN" -H 'Content-Type: application/json' \
  -d "{\"title\":\"devops-taskflow-lab05\",\"key\":\"$(cat /tmp/lab-git-05-gitea/clave/id_ed25519.pub)\"}"

# probar la autenticación SSH (puerto 2222 en el host)
ssh -i /tmp/lab-git-05-gitea/clave/id_ed25519 \
    -o UserKnownHostsFile=/tmp/lab-git-05-gitea/known_hosts \
    -o StrictHostKeyChecking=accept-new -T -p 2222 git@localhost
# -> "Hi taskflow! You've successfully authenticated..."
```

Dos caminos, una misma identidad:

| Método | Sirve para | Cómo se autentica |
|---|---|---|
| HTTP + token (PAT) | API REST, `git push` por HTTPS | cabecera `Authorization: token …` |
| SSH + clave | `git push/fetch/clone` por SSH | par de claves ed25519 |

## 3. Conectar el remoto y publicar

```bash
cd /tmp/lab-git-05-gitea/proyecto
git remote add origin http://localhost:3000/taskflow/mi-app-gitea-01.git
git remote -v

export GIT_ASKPASS=/tmp/lab-git-05-gitea/askpass.sh GIT_TERMINAL_PROMPT=0
git push -u origin main
git branch -vv
```

- `origin` es sólo un **nombre** para la URL del remoto (`git remote -v`).
- `-u` deja configurado el upstream: después `git push` / `git pull` sin
  argumentos.
- `GIT_ASKPASS` + `GIT_TERMINAL_PROMPT=0` = autenticación no interactiva y
  sin que la contraseña aparezca en pantalla ni en el historial.

## 4. Segundo desarrollador: clonar

```bash
git clone http://localhost:3000/taskflow/mi-app-gitea-01.git /tmp/lab-git-05-gitea/clon-devB
git -C /tmp/lab-git-05-gitea/clon-devB log --oneline
```

## 5. Flujo diario: push / fetch / pull

```bash
# en $PROYECTO
echo "- agregar healthcheck" >> README.md
git commit -am "docs: anotar healthcheck"
git push origin main
git status -sb              # ¿ahead o behind respecto de origin/main?

# en $CLON
git fetch origin
git status -sb
git branch -vv              # ve ahead/behind de cada rama
git pull                    # fetch + merge en un solo paso
```

Diferencia clave:

- `git fetch` = **bajar** los cambios remotos, sin tocar tu rama (seguro).
- `git pull` = `fetch` + `merge` (o `--rebase`) en tu rama actual.

Antes de trabajar: `git pull`. Antes de dudar: `git fetch` y mirar.

## 6. Tags en el remoto y `fetch --prune`

```bash
cd /tmp/lab-git-05-gitea/proyecto
git tag -a v1.0.0 -m "Primer release estable"
git push origin v1.0.0
git ls-remote --tags origin | grep v1.0.0      # incluye refs/tags/v1.0.0^{} (anotada)

# rama remota que después se borra desde Gitea:
git push origin main:refs/heads/feature/tmp-prune   # o desde la UI
git branch -r                                       # todavía aparece
git fetch --prune
git branch -r                                       # desaparece
```

Las ramas borradas en el servidor siguen figurando localmente hasta
`git fetch --prune` (`-p`).

## 7. El mismo tráfico por SSH

```bash
GIT_SSH_COMMAND="ssh -i /tmp/lab-git-05-gitea/clave/id_ed25519 \
  -o UserKnownHostsFile=/tmp/lab-git-05-gitea/known_hosts \
  -o StrictHostKeyChecking=accept-new" \
  git ls-remote ssh://git@localhost:2222/taskflow/mi-app-gitea-01.git
```

Y para que `origin` use SSH para siempre:

```bash
git remote set-url origin ssh://git@localhost:2222/taskflow/mi-app-gitea-01.git
git remote -v
```

> En los jobs de Actions la URL interna es `http://gitea:3000/…` (resuelve
> dentro de la red Docker); desde el host siempre `http://localhost:3000/…`.

---

## Verificaciones

| # | Qué comprueba | Cómo lo hace |
|---|---|---|
| 1 | `healthz` en `pass` | `curl /api/healthz` + `python3` |
| 2 | API responde la versión | `grep version` en `/api/v1/version` |
| 3 | El contenedor del stack está corriendo | `docker ps --filter status=running` |
| 4 | El token autentica como `taskflow` | `GET /api/v1/user` → `login` |
| 5 | La clave SSH quedó registrada | `GET /api/v1/user/keys` con ese título |
| 6 | `ssh -T` autenticó en el 2222 | salida con `successfully authenticated` |
| 7 | El repo existe con `default_branch=main` | `GET /api/v1/repos/…` |
| 8 | `origin` apunta al repo del lab | `git remote get-url origin` |
| 9 | El remoto publica `refs/heads/main` | `git ls-remote --heads origin` |
| 10 | `main` tiene upstream | `git branch -vv` con `origin/main` |
| 11 | Existe el segundo clon | `test -d $CLON/.git` |
| 12 | Ambos clones están en el mismo commit | `rev-parse HEAD` iguales |
| 13–14 | El tag `v1.0.0` llegó y es anotado | `ls-remote --tags` con `^{}` |
| 15 | `fetch --prune` limpió `feature/tmp-prune` | `git branch -r` sin esa rama |
| 16–18 | Proyecto en `main`, ambos working trees limpios | `symbolic-ref` + `--porcelain` |
| 19 | El askpass tiene permisos `700` | `stat -c %a` |

---

## Errores frecuentes

1. **`Authentication failed` en el push.** El askpass no está exportado
   (`export GIT_ASKPASS=…`) o el runtime no se cargó. Nunca pegues la
   contraseña en el comando: queda en el historial del shell.
2. **`Could not resolve hostname gitea:3000` desde el host.** Esa URL es
   interna del stack. Desde el host usá `localhost:3000`.
3. **`Permission denied (publickey)` por SSH.** Faltan `-i`, el puerto 2222
   o el `known_hosts` del lab; o la clave pública no se registró en Gitea.
4. **`fetch --prune` no borra nada.** Sólo elimina ramas remotas que **ya no
   existen en el servidor**: si no la borraste antes, sigue ahí.
5. **Commiteaste un token.** Si pasó, rotalo en Gitea de inmediato
   (Settings → Applications → Revoke) y sacalo del historial con
   `git filter-repo`; además el curso no versiona `gitea.env`.

---

## Limpieza

```bash
bash 01/cleanup/05_gitea_local_despliegue_y_remote.cleanup.sh
# para además borrar el repo del lab en Gitea:
CLEANUP_GITEA_LIVE=1 bash 01/cleanup/05_gitea_local_despliegue_y_remote.cleanup.sh
```

Por defecto **conserva** el repo `taskflow/mi-app-gitea-01` y el stack
(`taskflow-gitea-server`, `taskflow-gitea-runner`, su volumen y otros repos).
