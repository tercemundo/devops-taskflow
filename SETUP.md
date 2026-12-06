# Setup del entorno — `scripts/setup-debian.sh`

Pone una máquina Debian 12 recién instalada en condiciones de correr el curso
completo: crea el usuario `devops`, instala la toolchain, levanta el clúster
Kubernetes del curso y verifica que todo responda.

```bash
git clone https://github.com/tercemundo/devops-taskflow.git
cd devops-taskflow
sudo bash scripts/setup-debian.sh
```

Se corre **con sudo**. No es opcional: el script necesita crear el usuario
`devops`, escribir en `/usr/local/bin` y administrar el daemon de Docker.

---

## Requisitos de la máquina

| Recurso | Mínimo (todo salvo observabilidad) | Recomendado (curso completo) |
|---|---|---|
| RAM | **4 GB** + 4 GB de swap | **8 GB** |
| CPU | 2 vCPU | 4 vCPU |
| Disco | 25 GB | 40 GB |
| SO | Debian 12 "bookworm", amd64 | igual |

---

## ¿Corre con 4 GB?

Sí, **con swap**, y para todo el curso salvo Observabilidad (módulo 11). Estos
son números medidos en este repo, no estimaciones: trabajé con el *working set*
real de cada contenedor (descontando caché de página, que es memoria
reclamable).

Observabilidad va al final justamente por esto: es el único módulo que no entra
en 4 GB, así que conviene dejarlo para cuando el resto del recorrido ya está
hecho y se puede subir la VM a 8 GB.

### Clúster base, recién creado y vacío

| Contenedor | RAM real |
|---|---|
| `k3d-…-server-0` (k3s server + control-plane) | 599 MiB |
| `k3d-…-agent-0` (k3s agent + containerd) | 94 MiB |
| `k3d-…-agent-1` (k3s agent + containerd) | 139 MiB |
| `k3d-…-serverlb` (balanceador) | 15 MiB |
| **Total clúster vacío** | **847 MiB** |

Ese es el piso: lo que cuesta tener Kubernetes y Traefik andando, sin ningún lab.

### Qué agrega cada stack

| Stack | RAM extra | Se instala en |
|---|---|---|
| ArgoCD (sin UI, como el lab 08) | ~530 MiB | módulo 08 |
| Vault + External Secrets | ~184 MiB | módulo 09 |
| MariaDB | ~83 MiB | módulos 03 y 10 |
| App del integrador (frontend + API ×2 + worker) | ~155 MiB | módulo 10 |
| **App + ArgoCD + Vault + MariaDB** | **~950 MiB** | módulos 08–10 |
| Gitea + runner + registry (fuera del clúster) | ~350 MiB | módulos 06 y 10 |
| **Prometheus + Grafana + Loki + Tempo** | **~1.6 GiB** | módulo 11 |

El stack de observabilidad solo pesa más que todo el resto del curso junto:
**1411 MiB medidos solo en el nodo server**. Por eso el setup **no** lo instala
por defecto.

### La cuenta final

| Escenario | RAM en uso |
|---|---|
| Debian 12 recién instalado (SSH, systemd, cron) | ~300 MiB |
| + clúster vacío (847 MiB) | ~1.15 GiB |
| + módulos 08–10 (ArgoCD, Vault, MariaDB, app: ~950 MiB) | ~2.1 GiB |
| + Gitea, runner y registry (~350 MiB) | ~2.45 GiB |
| **Con 4 GB quedan ~1.5 GiB libres** | ✅ entra |
| + módulo 11 (observabilidad, ~1.6 GiB) | **~4.05 GiB** |
| **Con 4 GB no entra** | ❌ necesita 8 GB |
### Por qué el swap es obligatorio, no opcional

Con 4 GB y ~2.45 GiB en uso, el margen es de 1.5 GiB. Alcanza para el uso
normal, pero hay tres picos que lo rompen:

1. **El build de la imagen del frontend (Node).** Es el pico más alto del
   curso: el compilador de Vite más `npm install` pueden pedir 800 MiB–1 GiB
   de golpe, dentro de un contenedor que además compite con el clúster.
2. **El primer arranque de Prometheus**, si decidís hacer el módulo 11: indexa
   el WAL y pide memoria en ráfaga.
3. **Los builds de Docker en general** (módulos 02, 06 y 10).

Sin swap, el kernel mata el proceso: se ve como `Exit code 137`, `npm` que
desaparece, o un pod en `OOMKilled`. Con swap, el pico se absorbe con lentitud
en vez de con una falla.

```bash
# 4 GB de swap, persistente
sudo fallocate -l 4G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

Y bajá la agresividad del swap solo si te molesta la lentitud (con poca RAM,
mejor no tocarlo):

```bash
sudo sysctl vm.swappiness=10
```

### Disco

Los tres nodos del clúster guardan las imágenes del curso en su propio
`containerd`: **12.6 GB medidos** (6.4 GB server + 2.9 GB agent + 3.3 GB agent).
Sumale ~2 GB de imágenes de Docker del host, y el curso completo se acomoda en
25 GB con margen ajustado. Con 40 GB trabajás cómodo y te quedan snapshots de VM.

Los labs de Terraform del módulo 07 descargan providers: el setup configura
`TF_PLUGIN_CACHE_DIR` para que se bajen una sola vez (~300 MB) y no en cada lab.

### El nodo server concentra el control-plane

Con 3 nodos, el `server-0` corre el API, el scheduler, el controller-manager,
etcd **y** Traefik. Es el que más sufre: en las mediciones, 599 MiB en vacío
contra 94 y 139 de los agents. Si un lab deja pods colgados, el primero que se
queda sin memoria es ese nodo.

Por eso cada lab tiene su cleanup. Correlo antes de empezar el siguiente:

```bash
bash cleanup/03_kubernetes/01_lab_pods_deployments_estrategias.cleanup.sh
```

---

## Qué hace el setup, paso por paso

Son 13 pasos. Todos son idempotentes: si ya está hecho, lo detecta y sigue.

### 0. Usuario `devops`

Si el script se corre con `sudo` desde otro usuario:

1. Crea `devops` si no existe (`adduser`, sin contraseña).
2. Le da sudo sin contraseña en `/etc/sudoers.d/90-devops`. Es una VM de
   laboratorio y los scripts llaman a `sudo` desde procesos no interactivos.
3. **Ubica el repo en `/home/devops/devops-taskflow`.** Esto no es capricho:
   los scripts del curso tienen rutas absolutas a esa ubicación (72 archivos
   con `/home/devops/devops-taskflow-tools`, 10 con el repo). Si clonaste en
   otro lado, el script **copia** el repo ahí y **deja el original intacto**.
   Si ya hay algo en esa ruta y no parece el repo del curso, aborta sin tocar
   nada.
4. Se re-ejecuta como `devops` y sigue desde el paso 1.

### 1. Utilidades base

`curl`, `git`, `jq`, `unzip`, `gnupg`, `python3` + `venv`, `build-essential`,
`shellcheck`, `netcat`, `iproute2`.

### 2. Docker Engine + compose

Desde el repositorio oficial de Docker (no el `docker.io` de Debian, que está
atrasado). Agrega `devops` al grupo `docker`. Si el grupo todavía no aplica en
la sesión actual, usa `sg docker` para el resto del script — no hace falta
cerrar sesión.

### 3. kubectl

Última estable, desde `dl.k8s.io`.

### 4. k3d

**v5.9.0**, fijado. Este es el runtime de Kubernetes que usa el curso.

### 5. Helm 4

**v4.3.2**, fijado, y esto es importante: **el curso necesita Helm 4**. Los labs
de GitOps usan `--take-ownership --force-conflicts` para adoptar recursos que
ya existen sin recrearlos ni perder el PVC. Esa bandera no existe en Helm 3.

Por eso el setup **no** usa el instalador `get-helm-3`, que es lo que trae el
camino fácil y te deja con Helm 3. Descarga el binario de la versión 4 directo.

### 6. Kind y Terraform

Kind v0.24.0 (alternativa a k3d, se usa en el lab 07-03) y Terraform 1.17.3 con
caché de providers.

### 7. Node.js + npm

Node 22.x desde NodeSource. Lo necesita el build del frontend del módulo 10.

### 8. Supply chain del módulo 06

`actionlint`, `act`, `gt` (la CLI oficial de Gitea) y `trivy`. Estos van a
`~/devops-taskflow-tools/bin`, no a `/usr/local/bin`.

> Todas las URLs de descarga están verificadas: devuelven HTTP 200. Encontré y
> corregí una que daba 404 (el asset de `gt` se llama `gitea-cli-<ver>-linux-<arch>`,
> no `gt_<ver>_...`).

### 9. Ansible en venv

`~/devops-taskflow-tools/venvs/ansible` con `ansible-core`, `ansible-lint` y la
colección `community.general`. Los labs 05 y 07 esperan esa ruta exacta.

### 10. Estructura de `~/devops-taskflow-tools` y perfil

Crea `bin/`, `venvs/`, `logs/`, `helm/`, `chart-values/`, `recordings/` y agrega
a `~/.bashrc`:

```bash
export PATH="$HOME/devops-taskflow-tools/bin:$PATH"
export KUBECONFIG="$HOME/devops-taskflow-tools/kubeconfig"
export TF_PLUGIN_CACHE_DIR="$HOME/devops-taskflow-tools/terraform-plugin-cache"
```

Los scripts del curso exportan estas variables por su cuenta, así que funcionan
aunque no cargues el perfil. El perfil es para tu comodidad en la terminal.

### 11. Clúster `tf-lab`

```
k3d-tf-lab-server-0        1 vCPU   control-plane + Traefik
k3d-tf-lab-agent-0         1 vCPU
k3d-tf-lab-agent-extra-0   1 vCPU
```

```bash
k3d cluster create tf-lab --agents 2 --api-port 16443 \
  -p 18082:80@loadbalancer --wait
```

Por qué cada flag:

| Flag | Motivo |
|---|---|
| `--agents 2` | los labs de taints, affinity y drain necesitan 2 agents |
| `--api-port 16443` | puerto fijo; el kubeconfig se normaliza a él |
| `-p 18082:80@loadbalancer` | Traefik accesible desde el host en `:18082` |
| `--wait` | no sigue hasta que el API responda |

Si el clúster ya existe, **no lo toca**. No recrea, no borra, no modifica.

### 12. kubeconfig propio

Escribe `~/devops-taskflow-tools/kubeconfig`, separado de `~/.kube/config`
(no te ensucia el que uses para otros clústeres) y con permisos `0600`.

k3d genera el server como `https://0.0.0.0:16443`, que funciona de casualidad.
El script lo normaliza a `https://127.0.0.1:16443`: es lo que funciona siempre,
y es estable entre reinicios.

Verificado: con el kubeconfig normalizado se conecta por loopback y el Ingress
sirve HTTP 200 por el puerto publicado.

### 13. Verificación final

19 comprobaciones. Si alguna falla, el script sale con código 1.

```
OK    docker
OK    docker compose
OK    kubectl
OK    k3d
OK    helm 4
OK    kind
OK    terraform
OK    node >= 18
OK    npm
OK    git
OK    jq
OK    python3 venv
OK    ansible (venv)
OK    actionlint
OK    gt
OK    cluster responde
OK    nodos Ready
OK    ingressClass traefik
OK    2 agents
```

---

## Variables del setup

```bash
# todo, sin observabilidad (recomendado con 4 GB)
sudo bash scripts/setup-debian.sh

# incluye Prometheus + Grafana + Loki + Tempo (módulo 11; pide ~1.6 GiB más)
sudo -E WITH_MONITORING=1 bash scripts/setup-debian.sh

# sólo herramientas, sin crear el clúster
sudo -E SKIP_CLUSTER=1 bash scripts/setup-debian.sh

# otro nombre de clúster y otros puertos
sudo -E CLUSTER_NAME=otro INGRESS_PORT=9090 API_PORT=16443 bash scripts/setup-debian.sh
```

| Variable | Default | Qué hace |
|---|---|---|
| `DEVOPS_USER` | `devops` | usuario dueño del entorno |
| `CLUSTER_NAME` | `tf-lab` | nombre del clúster k3d |
| `INGRESS_PORT` | `18082` | puerto del host para Traefik |
| `API_PORT` | `16443` | puerto del host para la API de Kubernetes |
| `SKIP_CLUSTER` | `0` | `1` = no crea el clúster |
| `WITH_MONITORING` | `0` | `1` = instala el stack de observabilidad |

---

## Cómo comprobar que quedó bien

Abrí una sesión nueva (para que cargue `~/.bashrc`) y pedí:

```bash
kubectl get nodes
# k3d-tf-lab-agent-0         Ready   <none>
# k3d-tf-lab-agent-extra-0   Ready   <none>
# k3d-tf-lab-server-0        Ready   control-plane

kubectl get ingressclass
# traefik   traefik.io/ingress-controller

helm version --short
# v4.3.2+...

curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: cualquier.local' http://127.0.0.1:18082/
# 404  (Traefik responde: no hay Ingress para ese host, pero el router está vivo)
```

Si las tres primeras responden y el último devuelve un código HTTP (404 está
bien: significa que Traefik contestó), el entorno está listo.

---

## Desafíos en PDF

Cada módulo de los que usan el esquema nuevo tiene una carpeta `desafios/` con
un PDF por ejercicio:

```
01/desafios/desafio1.pdf  ...  desafio6.pdf
02/desafios/desafio1.pdf  ...  desafio9.pdf
03/desafios/desafio1.pdf  ...  desafio9.pdf
```

Cada PDF trae la consigna y la solución completa del ejercicio: objetivo,
datos del escenario (directorio, namespace, imágenes), los pasos a resolver y
la guía con los comandos y las salidas esperadas.

Se regeneran desde el repo, sin herramientas externas más allá de Chrome:

```bash
bash scripts/gen-desafios-modulo.sh 01 02 03
```

El generador toma la consigna del bloque `CONSIGNA` del script del lab y la
solución del `.md` correspondiente. Si editás un lab, volvé a correrlo y los PDF
se actualizan. Requiere `google-chrome` o `chromium` en el PATH.

---

## Ascii-cinema de las soluciones
Cada solución de los módulos 01, 02 y 03 tiene su corrida grabada en un `.cast`
de asciinema, al lado del `.md`:

```
03/soluciones/01_lab_pods_deployments_estrategias.cast
```

Reproducir una:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play \
  03/soluciones/01_lab_pods_deployments_estrategias.cast
```

Controles: `--speed 2` acelera, `--speed 0.5` frena, `Ctrl-C` corta.

Regrabar un ejercicio (rehace el escenario desde cero, corre el setup y graba
la solución):

```bash
bash scripts/record-lab.sh 03 01_lab_pods_deployments_estrategias
```

Los labs corren en décimas de segundo, así que el script reescribe los tiempos
del `.cast` a 8 ms por carácter visible (tope de 0,6 s por bloque). Sin eso la
reproducción es instantánea y no se lee.

**Requisito:** `asciinema` en `~/devops-taskflow-tools/venvs/asciinema`. El
script de setup no lo instala; creálo con:

```bash
python3 -m venv ~/devops-taskflow-tools/venvs/asciinema
~/devops-taskflow-tools/venvs/asciinema/bin/pip install asciinema
```

**Sobre secretos:** el `.cast` contiene todo lo que imprime el ejercicio. Los
labs usan credenciales ficticias (`rootsecret`, `cambiame`), nunca reales. Si
adaptás un ejercicio que use un secreto de verdad, no lo grabes.

---

## Cerrar un módulo y liberar imágenes
Cada módulo baja imágenes base (nginx, busybox, mariadb, python…) que después
quedan ocupando disco. `scripts/clean-img.sh` cierra el módulo en un solo paso:

```bash
bash scripts/clean-img.sh 02_docker          # muestra el plan, NO borra
bash scripts/clean-img.sh 02_docker --yes    # ejecuta
```

Hace tres cosas:

1. Corre todos los `cleanup/*.cleanup.sh` del módulo (contenedores, redes,
   volúmenes, directorios `/tmp/lab-*`).
2. Borra **sólo** las imágenes que ese módulo introdujo y que ningún módulo
   posterior vuelve a necesitar.
3. Limpia la caché de build.

**Ojo con los dos Docker.** Hay imágenes en dos lugares distintos:

| Dónde | Quién baja las imágenes | Qué módulos |
|---|---|---|
| Docker del host | los labs de Docker | 02 |
| containerd de cada nodo k3d | los labs de Kubernetes | 03, 08, 10, 11 |

Un `docker images` en el host no muestra `nginx` ni `busybox` aunque los labs de
Kubernetes las hayan descargado: están dentro de los nodos. El script limpia en
los dos lugares. Si querés verlas a mano:

```bash
docker exec k3d-tf-lab-agent-0 crictl images
```

**Qué se conserva siempre:** en el host, `rancher/k3s*` y `ghcr.io/k3d-io/*`
(si se borran, el clúster no arranca). Dentro de los nodos, todo `rancher/*`
(pause, coredns, traefik, klipper, metrics-server, local-path-provisioner) y
cualquier imagen que tenga un pod vivo.

**Por qué no borra todo:** si el criterio fuera "borrar todo lo que no esté
protegido", cerrar el módulo 01 borraría imágenes que en realidad descargó el
02. Por eso cada módulo declara las suyas y se consulta el orden: una imagen que
reaparece más adelante se conserva para no tener que bajarla de nuevo.

Ejemplo real, cerrando el 02:

```
SE CONSERVA
  mariadb:11.4          (la necesita un módulo posterior)
  python:3.12-slim      (la necesita un módulo posterior)
  registry:2            (la necesita un módulo posterior)
SE BORRA
  alpine:3.20
```

Si querés conservar alguna imagen puntual:

```bash
bash scripts/clean-img.sh 02_docker --yes --keep nginx:1.27-alpine
```

Una alternativa más agresiva, si te quedás sin disco y no te importa volver a
descargar todo:

```bash
docker system prune -a    # borra TODO lo no usado, incluido k3s: el clúster se rompe
```

Por eso no se recomienda: `k3d` necesita sus imágenes para recrear los nodos.

---

## Problemas comunes

**`permission denied` al usar docker**
El grupo `docker` se aplica al iniciar sesión. Cerrá y volvé a entrar, o
`newgrp docker`.

**`kubectl` no conecta**
Falta el kubeconfig. En una terminal manual:

```bash
export KUBECONFIG=$HOME/devops-taskflow-tools/kubeconfig
```

**Helm falla con `unknown flag: --take-ownership`**
Tenés Helm 3. El curso necesita Helm 4. Volvé a correr el setup: lo detecta y
lo reemplaza.

**El setup aborta con "ya existe y no parece el repo del curso"**
Hay algo en `/home/devops/devops-taskflow` que no es el repo. Movelo o borralo
vos, y volvé a correr el script. El script no pisa nada que no reconozca.

**`ImagePullBackOff` en el módulo 10**
El registry no es alcanzable desde los nodos. Corré el lab 00 del módulo 10:
conecta el registry a la red `k3d-tf-lab` y configura `certs.d` para que
containerd lo trate como HTTP.

**Un pod no arranca por falta de memoria (`OOMKilled`, `Exit code 137`)**
Estás al límite de RAM. Verificá el consumo real:

```bash
kubectl top pods -A --sort-by=memory | head -15
```

y corré los cleanups de los labs que ya terminaste.

**El build del frontend se queda sin memoria**
Es el pico más alto del curso. Sumá swap (ver arriba) o hacelo con el clúster
sin otros labs corriendo.

---

## Desinstalar

```bash
# borrar el clúster (se lleva todo lo que corrió adentro)
k3d cluster delete tf-lab

# borrar el stack de CI del módulo 06/10
docker rm -f taskflow-gitea-server taskflow-gitea-runner taskflow-cicd-registry

# borrar las herramientas del curso
rm -rf ~/devops-taskflow-tools
```

Los nombres de clúster y contenedores son los que busca el curso. Si los
cambiás, los scripts no los encuentran.
