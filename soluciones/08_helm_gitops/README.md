# Módulo 08 — Helm y GitOps

Empaquetado y despliegue declarativo: **Helm** para construir y versionar
charts, **GitOps con ArgoCD** para que el cluster converja al estado que vive en
Git.

| # | Lab | Tema | Namespaces | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_helm_chart_lint_template_install_rollback` | Anatomía de un chart, `lint`/`template`/`install`/`upgrade`/`rollback` | `taskflow-helm` | `HELM_CLEANUP_CONFIRM=taskflow-helm` |
| 02 | `02_lab_helm_dependencias_hooks_y_test` | Subcharts locales, `condition`, hooks (`pre-install`/`post-install`/`pre-delete`) y `helm test` | `taskflow-helm-deps` | `HELM_CLEANUP_CONFIRM=taskflow-helm-deps` |
| 03 | `03_lab_helm_values_schema_y_secretos` | Precedencia de values, `values.schema.json` y secretos cifrados fuera del chart | `taskflow-helm-values` | `HELM_CLEANUP_CONFIRM=taskflow-helm-values` |
| 04 | `04_lab_gitops_argocd_sync_drift_selfheal` | ArgoCD, `Application`, auto-sync, drift → self-heal, prune | `taskflow-argocd`, `taskflow-gitops-app` | `GITOPS_CLEANUP_CONFIRM=taskflow-gitops` |
| 05 | `05_lab_gitops_kustomize_applicationset_rollback` | Kustomize (base + overlays), `ApplicationSet`, rollback por `git revert` | `taskflow-argocd`, `taskflow-gitops-dev`, `taskflow-gitops-prod` | `GITOPS_CLEANUP_CONFIRM=taskflow-kustomize` |

## Orden sugerido

01 → 02 → 03 → **04 → 05**.

Los labs 04 y 05 son una progresión: el 04 enseña el ciclo básico de ArgoCD con
una `Application` escrita a mano; el 05 escala a varios entornos con
`ApplicationSet` y cierra con el rollback por Git.

## Requisitos

```bash
export PATH=/home/devops/devops-taskflow-tools/bin:$PATH
export KUBECONFIG=/home/devops/devops-taskflow-tools/kubeconfig
```

- Cluster k3d `tf-lab` operativo, con `monitoring` intacto (los labs lo verifican).
- `helm`, `kubectl`, `git`, `curl`, `docker`.
- Labs 01–03: sin dependencias externas (el 02 usa un subchart **local**).
- Labs 04–05: el stack de Gitea del módulo 06 (`scripts/06_cicd/00_setup_gitea_local.sh`).

### ⚠️ Red: ArgoCD tiene que alcanzar Gitea

ArgoCD corre **dentro** del cluster y clona el repo desde un pod. Gitea escucha
en el host en `127.0.0.1:3000`, y desde un pod eso es el propio pod
(`host.k3d.internal` no resuelve en este setup).

Solución (los generadores 04 y 05 la aplican solos, de forma idempotente y
reversible):

```bash
docker network connect k3d-tf-lab taskflow-gitea-server
docker inspect taskflow-gitea-server \
  --format '{{(index .NetworkSettings.Networks "k3d-tf-lab").IPAddress}}'
# 172.22.0.6   ← los pods lo usan como http://172.22.0.6:3000
```

- La IP se **lee en cada corrida**; no está hardcodeada.
- Los cleanups **no** desconectan la red: la conexión es inocua y el lab 05 la
  necesita apenas se corre después del 04.
- Para revertirla a mano: `docker network disconnect k3d-tf-lab taskflow-gitea-server`.

## Particularidades de los labs de GitOps

- **ArgoCD se instala sin `server`** (sin UI/API) para no consumir recursos: todo
  se verifica con `kubectl` sobre los CRDs. Consecuencia: hay que crear el
  `AppProject default` a mano (lo crea el server al arrancar).
- **El lab 05 reutiliza el ArgoCD del 04** si ya está instalado, y sólo habilita
  el controlador de `ApplicationSet`.
- **Los cleanups del 04 borran los CRDs** de ArgoCD si quedaron huérfanos (son
  cluster-scoped y sobreviven al `helm uninstall`); si no, una instalación
  posterior en otro namespace falla.
- **El cleanup del 05 no desinstala ArgoCD**: lo comparte con el 04.
- Los `.answers.sh` de 04 y 05 son **re-ejecutables**: resetean el estado deseado
  en Git antes y después de las pruebas.
- `GITOPS_SKIP_GIT_PUSH=1` saltea los pasos que escriben en el repo.

## Guías

Cada lab tiene su guía en `soluciones/08_helm_gitops/<lab>.md`, con la teoría, el
flujo observado (tiempos reales incluidos) y una tabla de errores comunes.

## Estado esperado al terminar

```bash
kubectl get ns | grep -E 'taskflow-helm|taskflow-argocd|taskflow-gitops'
helm list -A
```

Si corriste los cleanups con token, ninguno de esos namespaces debería quedar.
`monitoring` y `kube-system` deben seguir intactos siempre.
