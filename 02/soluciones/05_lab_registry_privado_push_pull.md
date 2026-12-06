# Solución — `05_lab_registry_privado_push_pull.sh`

**Script generador:** `02/scripts/05_lab_registry_privado_push_pull.sh`
**Escenario creado en:** `/tmp/lab-docker-registry`
**Respuesta ejecutable:** `02/soluciones/05_lab_registry_privado_push_pull.answers.sh`
**Tema:** registry Docker privado local (`registry:2`), `push`/`pull` de una imagen construida desde un `Dockerfile`, API `v2` y digests.

---

## 1. Instalar y levantar el registry local

La forma recomendada (sin instalar nada en el host) es el contenedor oficial:

```bash
docker volume create tf-lab-registry-data
docker run -d --name tf-lab-registry \
  -p 5000:5000 \
  -v tf-lab-registry-data:/var/lib/registry \
  registry:2
```

> Alternativa "instalada" en Debian/Ubuntu: `sudo apt install docker-registry`
> (servicio en el puerto 5000, datos en `/var/lib/docker-registry`).

Verificar la API (catálogo vacío al inicio):

```bash
curl -s http://localhost:5000/v2/_catalog ; echo     # {"repositories":[]}
```

---

## 2. Construir la imagen propia y subirla

```bash
cd /tmp/lab-docker-registry
docker build -t tf-lab-api:1.0 -f app/Dockerfile app
docker tag tf-lab-api:1.0 localhost:5000/tf-lab-api:v1
docker push localhost:5000/tf-lab-api:v1
```

> **Clave:** el nombre de la imagen debe llevar el prefijo `host:puerto/` del registry;
> eso es lo que le dice al daemon a dónde hacer `push`.

Consultar el catálogo y los tags:

```bash
curl -s http://localhost:5000/v2/_catalog ; echo
curl -s http://localhost:5000/v2/tf-lab-api/tags/list ; echo
```

---

## 3. "Perder" la imagen local y recuperarla con `pull`

```bash
docker rmi tf-lab-api:1.0 localhost:5000/tf-lab-api:v1
docker pull localhost:5000/tf-lab-api:v1
docker run -d --name tf-lab-api-run -p 18080:8000 localhost:5000/tf-lab-api:v1
curl -s http://localhost:18080/ ; echo
# {"service": "tf-lab-api", "status": "ok", "path": "/"}
```

---

## 4. Digest: identificador inmutable del contenido

```bash
docker images --digests | grep tf-lab-api
docker inspect --format '{{index .RepoDigests 0}}' localhost:5000/tf-lab-api:v1
# localhost:5000/tf-lab-api@sha256:...
```

Los tags son mutables; el `sha256` no. En producción se despliega por digest.

---

## 5. Notas de seguridad e infraestructura

- **HTTP sin TLS:** Docker acepta `localhost`/`127.0.0.0/8` sin configuración extra.
  Para un registry remoto por HTTP hay que declararlo en `/etc/docker/daemon.json`:

  ```json
  { "insecure-registries": ["registry.miempresa.local:5000"] }
  ```

  y reiniciar el daemon (`sudo systemctl restart docker`).
- **Producción:** TLS con certificados, autenticación (`htpasswd` o token),
  y política de borrado de tags viejos (`REGISTRY_STORAGE_DELETE_ENABLED=true` + garbage collect).

---

## 6. Verificación automática

```bash
bash 02/soluciones/05_lab_registry_privado_push_pull.answers.sh
```

Comprueba: el registry responde, el catálogo contiene `tf-lab-api` con tag `v1`,
la imagen se recuperó con `pull`, el contenedor responde en `:18080`, hay `RepoDigest`
y los datos quedaron persistidos en el volumen del registry.

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 02/soluciones/05_lab_registry_privado_push_pull.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 02 05_lab_registry_privado_push_pull
```

## 7. Limpieza

```bash
bash 02/cleanup/05_lab_registry_privado_push_pull.cleanup.sh
```
