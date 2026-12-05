# Módulo 10 — Proyecto integrador: de código a clúster

Seis laboratorios que recorren el **ciclo completo** de una aplicación real
(`app/`: backend FastAPI, audit-worker y frontend React) desde el repositorio
hasta el clúster, pasando por CI, build, despliegue, exposición y entrega
continua. Es el módulo que une todo lo anterior: **código → imagen → k8s →
Ingress → GitOps**.

| # | Ejercicio | Tema | Escenario |
|---|---|---|---|
| 00 | `00_setup_entorno_integrador` | toolchain, clúster k3d, `ingressClass traefik`, registry alcanzable desde los nodos | sin escenario (verifica el entorno) |
| 01 | `01_lab_ci_gitea_actions` | workflow de CI en Gitea Actions: 3 jobs (backend, audit, frontend) con tests reales | `/tmp/lab-app-ci` + repo Gitea `taskflow-cicd-10-ci` |
| 02 | `02_lab_build_push_registry` | build multi-stage de 3 imágenes y push con **tag inmutable** (SHA), digest y pull real | `/tmp/lab-app-build` (registry `127.0.0.1:5000`) |
| 03 | `03_lab_despliegue_k8s` | Namespace, ConfigMap/Secret, MariaDB StatefulSet+PVC, Deployments, Services, probes | `/tmp/lab-app-k8s` (namespace `taskflow-app`) |
| 04 | `04_lab_ingress_microservicios` | Ingress Traefik, enrutado por host y por path, `stripPrefix` a un segundo microservicio | `/tmp/lab-app-ingress` |
| 05 | `05_lab_helm_gitops` | chart Helm + overlays por entorno, ArgoCD, sync, drift y self-heal | `/tmp/lab-app-helm-gitops` (+ `taskflow-gitops`) |

## La aplicación

```text
app/
├── backend-api/      FastAPI + SQLAlchemy → MariaDB   (/api/tasks, /health/*, /metrics)
├── audit-worker/     microservicio de eventos          (/events, /health/live)
├── frontend/         React + Vite → nginx (SPA + proxy /api/)
├── compose.yaml      stack local completo
├── k8s/              core.yaml (9 objetos) + ingress.yaml
└── .gitea/workflows/ CI del monorepo
```

Flujo en ejecución:

```text
navegador ──► Ingress (Traefik) ──► frontend (nginx)
                                      ├── /        → SPA estática
                                      └── /api/    → backend-api ──► MariaDB
                                                         └──► audit-worker
```

## Reglas del módulo

- **Cada lab tiene su propio directorio en `/tmp`** con una marca
  `.taskflow-lab-owner`; ningún generador sobrescribe un directorio ajeno.
- **Cleanups con token**: `APP_CLEANUP_CONFIRM=<ruta-o-namespace>`. Sin token
  sólo listan lo que borrarían.
- **Secretos fuera de Git.** El `Secret db-credentials` se crea aparte con
  `kubectl create secret`; el repo nunca versiona contraseñas. Las credenciales
  de Gitea viven en `devops-taskflow-tools/gitea-runtime/gitea.env` y los
  answers las leen sin imprimirlas.
- **Tags inmutables.** Las imágenes se referencian por el SHA del commit, nunca
  por `latest`.
- **No se toca `monitoring`, Gitea, ArgoCD, ESO ni otros namespaces.** Cada lab
  borra sólo lo suyo, verificado por etiqueta de propiedad.

## Orden sugerido

1. **00** — validar el entorno: kubectl, helm, docker, clúster, ingressClass y
   que el registry sea alcanzable **desde los nodos** (no sólo desde el host).
2. **01** — CI: que cada push corra los tests de los tres servicios en Gitea
   Actions. Es donde aparecen los bugs reales (dependencias faltantes en
   `requirements.txt`).
3. **02** — build y push: tres imágenes multi-stage y un tag por SHA.
4. **03** — desplegar el stack base en Kubernetes, sin Ingress; probar por
   `port-forward`.
5. **04** — exponer por Ingress: host real, rutas por path y un segundo
   microservicio con `stripPrefix`.
6. **05** — empaquetar en Helm, instalar, hacer rollback y entregar por GitOps
   con ArgoCD (sync, drift, self-heal).

## Requisitos

- Clúster **k3d** `tf-lab` (3 nodos) con Traefik (`ingressClassName: traefik`).
- Registry local `taskflow-cicd-registry` en `127.0.0.1:5000`, conectado a la red
  `k3d-tf-lab` y con `certs.d/hosts.toml` HTTP en cada nodo (lo hace el lab 00).
- Gitea en `127.0.0.1:3000` con runner registrado (módulo 06).
- ArgoCD en `taskflow-argocd` (módulo 08) para el modo live del lab 05.
- Herramientas en `devops-taskflow-tools/bin`:

```bash
export PATH=/home/devops/devops-taskflow-tools/bin:$PATH
export KUBECONFIG=/home/devops/devops-taskflow-tools/kubeconfig
```

## Cómo se referencia la imagen dentro del clúster

El clúster **no** alcanza `127.0.0.1:5000` (dentro de un pod, `localhost` es el
propio pod). Los nodos resuelven el registry por su nombre de contenedor:

```text
taskflow-cicd-registry:5000/taskflow-api:<SHA>
taskflow-cicd-registry:5000/taskflow-audit:<SHA>
taskflow-cicd-registry:5000/taskflow-web:<SHA>
```

Por eso los manifiestos y el chart usan `taskflow-cicd-registry:5000` y **no**
`localhost:5000`. El lab 00 deja ese nombre resoluble y el registry en HTTP
plano (sin TLS) para que `crictl`/containerd puedan bajarlo.

## Documentación por ejercicio

- [`00_setup_entorno_integrador.md`](00_setup_entorno_integrador.md)
- [`01_lab_ci_gitea_actions.md`](01_lab_ci_gitea_actions.md)
- [`02_lab_build_push_registry.md`](02_lab_build_push_registry.md)
- [`03_lab_despliegue_k8s.md`](03_lab_despliegue_k8s.md)
- [`04_lab_ingress_microservicios.md`](04_lab_ingress_microservicios.md)
- [`05_lab_helm_gitops.md`](05_lab_helm_gitops.md)

## Validación rápida de cada lab

```bash
bash soluciones/10_app_integrador/00_setup_entorno_integrador.answers.sh
bash soluciones/10_app_integrador/01_lab_ci_gitea_actions.answers.sh
bash soluciones/10_app_integrador/02_lab_build_push_registry.answers.sh
bash soluciones/10_app_integrador/03_lab_despliegue_k8s.answers.sh
bash soluciones/10_app_integrador/04_lab_ingress_microservicios.answers.sh
bash soluciones/10_app_integrador/05_lab_helm_gitops.answers.sh          # local
GITOPS_LIVE=1 bash soluciones/10_app_integrador/05_lab_helm_gitops.answers.sh  # GitOps
```

## Limpieza completa del módulo

Se hace **en orden inverso** (lo último desplegado se borra primero) y cada paso
pide su token:

```bash
# 05: Application de ArgoCD + namespace GitOps + escenario
APP_CLEANUP_CONFIRM=/tmp/lab-app-helm-gitops \
  bash cleanup/10_app_integrador/05_lab_helm_gitops.cleanup.sh

# 04: sólo Ingress y Middleware (el stack base sigue)
APP_CLEANUP_CONFIRM=/tmp/lab-app-ingress \
  bash cleanup/10_app_integrador/04_lab_ingress_microservicios.cleanup.sh

# 03: namespace taskflow-app completo + escenario
APP_CLEANUP_CONFIRM=taskflow-app \
  bash cleanup/10_app_integrador/03_lab_despliegue_k8s.cleanup.sh

# 02: escenario (y opcionalmente las imágenes del tag)
APP_CLEANUP_CONFIRM=/tmp/lab-app-build \
  bash cleanup/10_app_integrador/02_lab_build_push_registry.cleanup.sh

# 01: repo de Gitea + escenario
APP_CLEANUP_CONFIRM=/tmp/lab-app-ci \
  bash cleanup/10_app_integrador/01_lab_ci_gitea_actions.cleanup.sh
```

> **Orden.** Borrar la `Application` antes que su namespace evita dejar recursos
> huérfanos: el finalizer de ArgoCD limpia lo que gestiona. El release Helm de
> `taskflow-app` se conserva salvo `APP_CLEANUP_HELM=1`.

## Qué demuestra el módulo

| Concepto | Dónde se ve |
|---|---|
| CI con tests reales | lab 01: un `requirements.txt` incompleto rompe el job |
| Inmutabilidad de imágenes | lab 02: tag por SHA + digest verificado |
| readiness vs liveness | lab 03: la DB va en readiness, nunca en liveness |
| Inicialización perezosa del esquema | lab 03: backend que arranca antes que MariaDB |
| Rolling update sin downtime | lab 03: `maxUnavailable: 0` |
| Enrutado por path + `stripPrefix` | lab 04: un host, dos microservicios |
| Overlays por entorno | lab 05: misma plantilla, dev y prod |
| Adopción de recursos vivos | lab 05: `--take-ownership --force-conflicts` |
| GitOps de verdad | lab 05: drift revertido por `selfHeal` |
