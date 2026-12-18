# devops-taskflow

Curso práctico de DevOps en Debian 12: **9 módulos, 70 laboratorios**, todos
ejecutables, con guía, solución verificable y limpieza de los recursos.

El último módulo es un proyecto integrador completo: una aplicación real
(frontend React + API FastAPI + worker de auditoría) con CI en Gitea Actions,
build y push a un registry local, despliegue en Kubernetes, exposición por
Ingress con Traefik y entrega GitOps con Helm + ArgoCD.

- **Leé esto primero:** [`leer.md`](leer.md) — tres problemas que cuestan
  tiempo si no los sabés antes (locale, módulos acumulativos, inotify).
- **Instalación:** [`SETUP.md`](SETUP.md) — setup automático, requisitos de RAM
  y disco medidos, y solución de problemas.
- **Índice de los 70 labs:** [`README_EJERCICIOS.md`](README_EJERCICIOS.md)
- **Soluciones:** [`soluciones/README.md`](soluciones/README.md)

---

## Requisitos de la máquina

> Los números de RAM y disco están medidos, no estimados. El detalle completo,
> con el consumo de cada stack y qué hacer si te quedás corto, está en
> [`SETUP.md`](SETUP.md).

| Recurso | Mínimo (módulos 01–03, 05–10) | Recomendado (curso completo, con observabilidad) |
|---|---|---|
| RAM | **4 GB** (con 4 GB de swap) | **8 GB** |
| CPU | 2 vCPU | 4 vCPU |
| Disco | 25 GB | 40 GB |
| SO | Debian 12 (bookworm), amd64 | igual |

El módulo 11 (observabilidad) instala Prometheus, Grafana, Loki y Tempo, que
suman **~1.6 GiB de RAM**. Por eso no se instala por defecto: con 4 GB de RAM
conviene saltearlo o sumar swap.

---

## Instalación

El setup tiene que correr **con sudo**: crea (si hace falta) el usuario `devops`,
le da sudo sin contraseña, instala toda la toolchain y levanta el clúster.

```bash
git clone https://github.com/tercemundo/devops-taskflow.git
cd devops-taskflow
sudo bash scripts/setup-debian.sh
```

Si lo clonaste en otro lado, el script **copia** el repo a
`/home/devops/devops-taskflow` (las rutas del curso son absolutas) y deja el
original intacto. No borra nada.

Después del setup, abrí una sesión nueva (o `source ~/.bashrc`) y verificá:

```bash
kubectl get nodes            # 1 control-plane + 2 agents, todos Ready
kubectl get ingressclass     # traefik
helm version --short         # v4.x  (obligatorio)
```

### Qué instala

| Componente | Versión | Para qué |
|---|---|---|
| Docker Engine + compose | última estable | contenedores, labs 02 y 06 |
| k3d | v5.9.0 | clúster Kubernetes del curso |
| kubectl | última estable | 03, 07, 08, 09, 10 |
| Helm | **v4.3.2** | 08 y 10 (`--take-ownership` es de Helm 4) |
| Terraform | 1.17.3 | módulo 07, con caché de providers |
| Kind | v0.24.0 | alternativa a k3d en el lab 07-03 |
| Node.js + npm | 22.x | build del frontend en el lab 10-01 |
| Ansible + ansible-lint | venv propio | módulos 05 y 07 |
| actionlint, act, gt, trivy | fijas | módulo 06 (CI y supply chain) |

### El clúster

```
k3d-tf-lab-server-0        1 vCPU / 1.5 GB   control-plane + Traefik
k3d-tf-lab-agent-0         1 vCPU / 1 GB
k3d-tf-lab-agent-extra-0   1 vCPU / 1 GB
```

- Ingress de Traefik publicado en `http://127.0.0.1:18082`
- API de Kubernetes en `https://127.0.0.1:16443`
- `kubeconfig` propio en `~/devops-taskflow-tools/kubeconfig`
  (no toca `~/.kube/config`)
- Dos agents porque los labs de taints, affinity y drain necesitan más de un nodo

### Variables del setup

```bash
sudo bash scripts/setup-debian.sh                 # todo, sin observabilidad
sudo -E WITH_MONITORING=1 bash scripts/setup-debian.sh   # incluye Prometheus/Loki/Tempo
sudo -E SKIP_CLUSTER=1 bash scripts/setup-debian.sh      # sólo herramientas
sudo -E CLUSTER_NAME=otro INGRESS_PORT=9090 bash scripts/setup-debian.sh
```

Es idempotente: si el clúster ya existe, no lo recrea; si una herramienta ya
está, no la reinstala.

---

## Los 9 módulos

| # | Módulo | Labs | Tema |
|---|---|---|---|
| 01 | `01/` **Git** | 12 | Git desde cero + Gitea local: config, staging, historial, ramas, remotos, PR y Actions; luego conflictos, reflog, stash, bisect, force-with-lease |
| 02 | `02/` **Docker** | 9 | Imágenes, volúmenes, redes, registry, healthchecks |
| 03 | `03/` **Kubernetes** | 15 | Pod básico, ciclo de vida, events, self-healing, dry-run, ConfigMap/Secret, taints, QoS, affinity/drain, Services/NetworkPolicy, StatefulSet/PVC, HPA, StatefulSet identidad, DaemonSet |
| 04 | `04/` **Gitea Actions** | 7 | Gitea Actions: CI, registry, runners, supply chain |
| 05 | `05/` **Terraform + Ansible** | 7 | Terraform + Ansible: estado, módulos, roles, vault, hardening |
| 06 | `06/` **Helm + GitOps** | 5 | Charts, hooks, values schema, ArgoCD, ApplicationSet |
| 07 | `07/` **Vault + External Secrets** | 3 | Vault: servidor, barrier/rekey, External Secrets |
| 08 | `08/` **Proyecto Integrador** | 6 | Proyecto integrador de punta a punta |
| 09 | `09/` **Observabilidad** | 7 | Prometheus, PromQL, Alertmanager, Loki, Tempo (al final: necesita 8 GB) |

El índice detallado, con el objetivo de cada lab, está en
[`README_EJERCICIOS.md`](README_EJERCICIOS.md).

### Estructura

Todos los módulos (`01` a `09`) agrupan todo lo suyo en una sola carpeta:

```
01/scripts/NN_lab_*.sh                    generador: crea el escenario del ejercicio
01/soluciones/NN_lab_*.md                 guía paso a paso
01/soluciones/NN_lab_*.answers.sh         solución ejecutable y verificable
01/soluciones/NN_lab_*.cast               ascii-cinema: la corrida completa grabada
01/cleanup/NN_lab_*.cleanup.sh            borra lo que creó el lab
01/desafios/desafioN.pdf                  el desafío para entregar: consigna + solución
```

En `scripts/` viven las herramientas del curso:

```
scripts/setup-debian.sh          instala la toolchain y crea el clúster
scripts/run-modulo.sh            corre y valida todos los labs de un módulo
scripts/cleanup_total-mod.sh     desarma un módulo entero (o el curso)
scripts/record-lab.sh            graba los .cast de ascii-cinema
scripts/gen-desafios-modulo.sh   genera los PDF de desafíos
scripts/clean-img.sh             borra imágenes por módulo
```

Los PDF de `desafios/` se regeneran desde el propio repo:

```bash
bash scripts/gen-desafios-modulo.sh 01 02 03 04 05 06 07 08 09
```

Cada lab se hace así:

```bash
# 1. generar el escenario
bash 03/scripts/01_lab_pods_deployments_estrategias.sh

# 2. hacer el ejercicio siguiendo la guía
less 03/soluciones/01_lab_pods_deployments_estrategias.md

# 3. comparar con la solución (verifica de verdad, no sólo imprime)
bash 03/soluciones/01_lab_pods_deployments_estrategias.answers.sh

# 4. ver la corrida grabada, si preferís mirarla antes de hacerla
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play \
  03/soluciones/01_lab_pods_deployments_estrategias.cast

# 5. limpiar ese lab
bash 03/cleanup/01_lab_pods_deployments_estrategias.cleanup.sh
```

### Limpiar un módulo entero

Los ejercicios de un módulo se apoyan unos en otros: en el `08`, el lab 03
despliega el stack, el 04 le publica el Ingress y el 05 lo empaqueta en Helm.
Por eso el cleanup de un lab suelto no alcanza cuando terminaste de practicar
— tenés que desarmar la cadena completa, y en orden inverso:

```bash
bash scripts/cleanup_total-mod.sh --dry-run        # ver qué se borraría
bash scripts/cleanup_total-mod.sh 08 --si          # limpiar el módulo 08
bash scripts/cleanup_total-mod.sh 06 07 --si       # varios módulos
bash scripts/cleanup_total-mod.sh --todo --si      # todos, de 01 a 09
```

Respeta la confirmación que pide cada cleanup (no inventa tokens: la lee del
propio mensaje del cleanup) y al final verifica que no se haya llevado puesta
la infraestructura compartida: clúster `k3d`, `kube-system`, `monitoring` y
Traefik. **Nunca** borra el clúster, el registry ni las imágenes ya subidas.
El stack de Gitea sólo se borra con `--with-gitea`, y avisa que los labs de
`04` y `08` dejan de funcionar hasta levantarlo de nuevo.

Para correr un módulo completo y validarlo:

```bash
bash scripts/run-modulo.sh 08       # 06 y 08 corren en secuencia, por defecto
bash scripts/run-modulo.sh 03       # el resto, lab por lab con limpieza previa
bash scripts/run-modulo.sh 08 --keep  # deja el módulo montado al terminar
```

---

## Orden sugerido en una VM con 4 GB

Los módulos 01, 02, 03, 04, 05, 06, 07 y 08 funcionan con 4 GB. Sólo el 09
necesita el stack de observabilidad:

```bash
# base del curso (sin observabilidad)
sudo bash scripts/setup-debian.sh

# ir módulo por módulo: 01 → 02 → 03 → 04 → 05 → 06 → 07 → 08 → 09
```

Para el módulo 09, sumá swap o RAM y corré:

```bash
sudo -E WITH_MONITORING=1 bash scripts/setup-debian.sh
```

### Módulo 08 en 4 GB

El proyecto integrador levanta además el stack de CI (Gitea + runner +
registry) fuera del clúster: unos **350 MiB** extra. Con 4 GB entra, pero el
build de la imagen del frontend (Node) es el pico de memoria más alto del curso.
Si el build se queda sin memoria, agregá swap:

```bash
sudo fallocate -l 4G /swapfile && sudo chmod 600 /swapfile
sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

El desglose completo de memoria (clúster vacío, cada stack, la cuenta final)
está en [`SETUP.md`](SETUP.md#corre-con-4-gb).

---

## Limpieza

**Al terminar de practicar**, desarmá los módulos que usaste. Los ejercicios
de un módulo se apoyan unos en otros, así que hay que limpiarlos juntos y en
orden inverso — de eso se encarga `cleanup_total-mod.sh`:

```bash
bash scripts/cleanup_total-mod.sh --dry-run     # ver qué se borraría
bash scripts/cleanup_total-mod.sh --todo --si   # todos los módulos
```

Deja en pie el clúster, Traefik, `monitoring` y el registry, porque los usan
varios módulos. Si querés además borrar el stack de Gitea:

```bash
bash scripts/cleanup_total-mod.sh --todo --si --with-gitea
```

Y sólo si vas a desarmar TODO el entorno del curso:

```bash
k3d cluster delete tf-lab
docker rm -f taskflow-gitea-server taskflow-gitea-runner
```

> El registry (`tf-lab-registry` o `taskflow-cicd-registry`) y sus imágenes no
> se borran con los cleanups: los labs de `08` las reutilizan. Si querés
> limpiarlas, `bash scripts/clean-img.sh` las borra por módulo.

Los nombres de clúster y contenedores son los que busca el curso. Si los
cambiás, los scripts no los encuentran.

---

## Problemas comunes

**`permission denied` al usar docker**
Cerrá sesión y volvé a entrar (el grupo `docker` se aplica al iniciar sesión).

**`kubectl` no conecta**
Faltó exportar el kubeconfig. Los scripts lo hacen solos, pero en una terminal
manual: `export KUBECONFIG=~/devops-taskflow-tools/kubeconfig`

**`ImagePullBackOff` en el módulo 08**
El registry no está alcanzable desde los nodos. Corré el lab 00 del módulo 08,
que conecta el registry a la red `k3d-tf-lab`, le pone el alias DNS que usan
los manifiestos y configura `certs.d`.

**Un lab falla y el anterior había funcionado**
Los labs de un módulo se encadenan: si limpiaste el módulo entre uno y otro,
el siguiente se queda sin la base que espera. Corré el módulo completo con
`bash scripts/run-modulo.sh 08`, que respeta la secuencia.

**Helm falla con `unknown flag: --take-ownership`**
Tenés Helm 3. El curso necesita Helm 4: `sudo bash scripts/setup-debian.sh` lo
instala.

**El pod no arranca por falta de memoria en un nodo**
Con 4 GB, el nodo server concentra el control-plane. Cerrá otros labs
(`cleanup/...`) antes de empezar uno nuevo.
