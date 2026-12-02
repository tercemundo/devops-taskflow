# Stack local de Gitea Actions

Entorno reproducible para los seis labs de CI/CD, sin GitHub, GHCR ni credenciales reales.

## Componentes

- **Gitea 28.4.0**, publicado sólo en `127.0.0.1:3000` y `127.0.0.1:2222`.
- **Runner 5-dind**, con Docker-in-Docker aislado y nombre `taskflow-docker-01`.
- Red Compose `taskflow-gitea-actions-net`.
- Labels `ubuntu-latest`, `linux` y `lab-host`.
- Gitea Container Registry, con autenticación ficticia local.
- Credenciales generadas en `/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env` (`0600`).

El runner **no monta `/var/run/docker.sock` del host**. En su configuración DinD,
`container.network: host` representa el namespace del contenedor runner, no el host físico.
Así los jobs pueden resolver `gitea:3000` y `registry:5000` en la red Compose.

## Inicialización

Desde la raíz del repositorio:

```bash
bash scripts/06_cicd/00_setup_gitea_local.sh
```

El setup es idempotente: crea sólo lo que falta, conserva los objetos existentes y verifica
el runner por API (`online` y no deshabilitado).

- UI: <http://localhost:3000>
- Usuario ficticio: `taskflow`
- Repo base: `taskflow/taskflow-cicd`
- Credenciales: `/home/devops/devops-taskflow-tools/gitea-runtime/gitea.env`

El archivo contiene secretos ficticios; no lo imprimas ni lo subas al repositorio.

## Uso de gt

Instalado en `/home/devops/devops-taskflow-tools/bin/gt`:

```bash
export PATH=/home/devops/devops-taskflow-tools/bin:$PATH
set -a
source /home/devops/devops-taskflow-tools/gitea-runtime/gitea.env
set +a
export GITEA_CLI_HOST="$GITEA_LOCAL_URL"

gt --host "$GITEA_LOCAL_URL" auth status
gt --host "$GITEA_LOCAL_URL" repo list
gt --host "$GITEA_LOCAL_URL" runner list --global
```

`gt` reemplaza a `tea` como CLI oficial de Gitea. `GITEA_CLI_HOST` evita que el cliente
intente usar desde el host la dirección interna `gitea:3000` reservada para los jobs.

## Workflows y registries

Los workflows viven en `.gitea/workflows/` y usan:

```yaml
- uses: builtin:checkout
```

No descargan acciones externas. Para publicar imágenes en Gitea Container Registry se usa un
PAT local con `write:package`; `GITEA_TOKEN` del job no reemplaza esa credencial.

Desde el host se usa `localhost:3000/taskflow/<imagen>`. Dentro de los jobs se usa
`gitea:3000/taskflow/<imagen>`. El daemon DinD acepta esos registries HTTP sólo dentro del
entorno aislado del lab. El lab 03 usa además `registry:2` en `127.0.0.1:5000`.

## Grabación

La demostración del setup quedó grabada en:

```text
/home/devops/devops-taskflow-tools/recordings/00_setup_gitea_local.cast
```

Muestra el stack ya levantado, dos pasadas idénticas del setup (sin duplicados),
la verificación del runner y del repositorio base, y los permisos `0600` del archivo
de credenciales. La corrida real dura menos de un segundo; el script agrega pausas
de 1,2 s entre pasos para que la grabación sea legible. No contiene tokens ni contraseñas.

Regenerarla:

```bash
/home/devops/devops-taskflow-tools/venvs/asciinema/bin/asciinema rec \
  --overwrite \
  --title "Gitea Actions local - 00 setup (idempotente)" \
  --cols 100 --rows 30 \
  --command /home/devops/devops-taskflow-tools/recordings/record-00.sh \
  /home/devops/devops-taskflow-tools/recordings/00_setup_gitea_local.cast
```

Reproducirla:

```bash
/home/devops/devops-taskflow-tools/venvs/asciinema/bin/asciinema play \
  /home/devops/devops-taskflow-tools/recordings/00_setup_gitea_local.cast
```

## Backup y limpieza

Antes de actualizar Gitea se guardó un dump en:

```text
/home/devops/devops-taskflow-tools/gitea-runtime/backups/gitea-before-28.zip
```

Para eliminar **todo el stack**, incluidos repos, paquetes, volúmenes y credenciales locales:

```bash
GITEA_CLEANUP_CONFIRM=taskflow-gitea \
  bash cleanup/06_cicd/00_setup_gitea_local.cleanup.sh
```

La confirmación es obligatoria. La limpieza de cada lab individual conserva Gitea, sus
runners y los objetos remotos, salvo opt-in explícito documentado en su guía.
