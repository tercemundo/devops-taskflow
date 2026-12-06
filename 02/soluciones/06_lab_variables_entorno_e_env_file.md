# Solución — `06_lab_variables_entorno_e_env_file.sh`

**Script generador:** `02/scripts/06_lab_variables_entorno_e_env_file.sh`
**Escenario creado en:** `/tmp/lab-docker-env`
**Respuesta ejecutable:** `02/soluciones/06_lab_variables_entorno_e_env_file.answers.sh`
**Tema:** pasar configuración a contenedores con `-e`, `--env-file` y Compose; precedencia y riesgos de filtrar secretos.

---

## 1. Valores puntuales con `-e`

```bash
cd /tmp/lab-docker-env
docker build -t tf-lab-env:1.0 -f app/Dockerfile app
docker run --rm -e APP_ENV=production -e LOG_LEVEL=debug tf-lab-env:1.0
docker run --rm -e APP_ENV=production alpine:3.20 printenv APP_ENV
```

`-e` **sin valor** toma la variable del entorno del **host**:

```bash
MY_VAR=desde_el_host docker run --rm -e MY_VAR alpine:3.20 printenv MY_VAR
# desde_el_host
```

---

## 2. Muchas variables con `--env-file`

Formato `CLAVE=valor`, una por línea, **sin** `export` (comentarios con `#`):

```bash
cat app.env
docker run --rm --env-file app.env tf-lab-env:1.0
```

---

## 3. Qué guarda realmente el daemon

Las variables quedan en la **configuración del contenedor** (visibles con `inspect`):

```bash
CID=$(docker run -d --env-file app.env alpine:3.20 sleep 300)
docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$CID"
docker exec "$CID" printenv DB_HOST
docker rm -f "$CID"
```

---

## 4. Precedencia (de menor a mayor)

`ENV` del Dockerfile → `--env-file` → `-e` → valor fijado dentro del proceso.

```bash
docker run --rm --env-file app.env alpine:3.20 printenv LOG_LEVEL
# info   (del archivo)
docker run --rm --env-file app.env -e LOG_LEVEL=trace alpine:3.20 printenv LOG_LEVEL
# trace  (el -e pisa al archivo)
```

En **Compose** ocurre lo mismo: `environment:` tiene prioridad sobre `env_file:`
(ver `compose.env.example.yaml`):

```bash
docker compose -f compose.env.example.yaml run --rm api
# APP_ENV=production  (environment) aunque app.env diga staging
docker compose -f compose.env.example.yaml down -v
```

---

## 5. Seguridad

- Cualquier usuario con acceso al daemon ve las `-e` con `docker inspect`.
- Los `ENV` del Dockerfile quedan en la imagen (`docker history`).
- Para secretos: archivos montados (`-v secreto:/run/secreto:ro`), Docker/Compose
  Secrets o un gestor (Vault, SSM…). **Nunca** `--build-arg` con secretos.

---

## 6. Verificación automática

```bash
bash 02/soluciones/06_lab_variables_entorno_e_env_file.answers.sh
```

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/06_lab_variables_entorno_e_env_file.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 06_lab_variables_entorno_e_env_file
```

## 7. Limpieza

```bash
bash 02/cleanup/06_lab_variables_entorno_e_env_file.cleanup.sh
```
