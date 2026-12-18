# Batería de Laboratorios Hands-On Generables por Bash (`devops-taskflow`)

Cada módulo es una carpeta numerada (`01/` … `09/`) con sus tres árboles:
`scripts/` (genera el escenario), `soluciones/` (guía + respuesta ejecutable +
ascii-cinema) y `cleanup/` (borra sólo lo del ejercicio). Todo corre sobre
**Debian 12**.

> **Nombres descriptivos:** `01/` Git, `02/` Docker, `03/` Kubernetes, `04/` Gitea Actions, `05/` Terraform + Ansible, `06/` Helm + GitOps, `07/` Vault + External Secrets, `08/` Proyecto Integrador, `09/` Observabilidad.

## Índice de Scripts Generadores

### 1. **Git** — Git y Gitea Local desde Cero (`01/`)

Bloques 01 a 05 del curso más un ejercicio de integración. Los seis primeros
labs son progresivos: de `git --version` y `git config` hasta publicar por
Pull Request con CI corriendo en el Gitea local del curso. Los seis siguientes
(07 a 12) son los ejercicios de maestría de siempre.

* `01_fundamentos_git_y_configuracion.sh`: Qué es Git y su modelo distribuido, versión e instalación, identidad global en un HOME aislado, alias (`st`, `lg`, `tree`), `git init`, primer commit y `git status`/`git diff` sin commits.
* `02_ciclo_local_staging_diff_gitignore.sh`: Las tres áreas de trabajo, `git status -s`, staging selectivo con `git restore --staged`, commits atómicos con convención (`feat`/`fix`/`docs`) y un `.gitignore` que excluye `.env`, `node_modules/`, `dist/` y `*.log` pero conserva `importante.log`.
* `03_historial_amend_reset_revert_reflog_tag.sh`: `git commit --amend` (archivo olvidado y typo), `git restore`, los tres modos de `git reset`, `git revert` sin reescribir historia, rescate con `git reflog` y tag anotado `v1.0.0`.
* `04_ramas_merge_conflictos_stash_rebase.sh`: `git switch` y renombre de ramas, fast-forward vs three-way, conflicto real en `routes.js` resuelto en 4 pasos, `git stash`, `git rebase`, `git cherry-pick` y mantenimiento con `branch -d/-D` y `clean`.
* `05_gitea_local_despliegue_y_remote.sh`: Stack Gitea del curso (`:3000` / SSH `:2222`), autenticación por token y por clave SSH, `git remote add origin`, `push -u`, clon de un segundo desarrollador, flujo `push`/`fetch`/`pull`, publicación de tags y `fetch --prune`.
* `06_integracion_pr_proteccion_y_actions.sh`: Workflow `.gitea/workflows/ci.yml` con `builtin:checkout` en el runner local, protección de `main` por API (`enable_push:false`), push directo rechazado, Pull Request y merge por API y runs de Actions en verde.
* `07_setup_conflictos_rebase.sh`: Genera un conflicto real en `database.py` entre pool de conexiones y timeouts, más un commit `wip:` para limpiar con `git rebase -i`.
* `08_rescate_reflog_y_hooks.sh`: Simula pérdida de código tras `git reset --hard` para rescatar con `git reflog` e instala un `pre-commit` hook que bloquea secretos.
* `09_stash_worktree_flujo_paralelo.sh`: Flujo paralelo con `git stash` y `git worktree`, sin perder trabajo en curso.
* `10_cherry_pick_revert_integracion.sh`: Llevar un commit puntual a otra rama con `cherry-pick` y deshacer un cambio ya publicado con `revert`.
* `11_bisect_regresion_y_versionado.sh`: Encontrar con `git bisect` el commit que introdujo una regresión y etiquetar versiones.
* `12_remoto_rebase_y_force_with_lease.sh`: Rebase sobre un remoto compartido y push seguro con `--force-with-lease`.

### 2. **Docker** — Docker & Compose (`02/`)
* `01_lab_volumenes_y_persistencia.sh`: Práctica de volúmenes nombrados, *bind mounts* de inicialización SQL, destrucción de contenedor sin pérdida de datos y `mariadb-dump`.
* `02_lab_multistage_optimizacion.sh`: Comparativa entre un `Dockerfile.bad` pesado/root y la construcción de un `Dockerfile.good` Multi-Stage con entorno virtual y `USER 1001`.
* `03_lab_redes_aisladas_compose.sh`: Diagnóstico de *race condition* al arrancar API + MariaDB, aislamiento con `internal: true` y `healthcheck.sh`.
* `04_lab_save_load_y_export_import.sh`: Transportar imágenes entre máquinas con `save`/`load` y entender `export`/`import` sobre el filesystem.
* `05_lab_registry_privado_push_pull.sh`: Levantar un registry privado, taggear, publicar y consumir desde otro host.
* `06_lab_variables_entorno_e_env_file.sh`: Variables de entorno, `env_file`, precedencia y por qué no se hornean secretos en la imagen.
* `07_lab_build_args_labels_y_cache.sh`: `ARG` vs `ENV`, labels de metadata y cómo funciona la caché de capas.
* `08_lab_healthcheck_restart_y_diagnostico.sh`: `HEALTHCHECK`, políticas de reinicio y diagnóstico de un contenedor enfermo.
* `09_lab_logs_rotacion_y_stats.sh`: Drivers de log, rotación acotada y `docker stats` para medir consumo real.

### 3. **Kubernetes** — Kubernetes (`03/`)
* `01_lab_pod_basico_nginx.sh`: Qué es un Pod, crear uno con nginx, inspección básica (get, describe, logs, exec) y mortalidad: borrar el Pod y ver que no vuelve.
* `02_lab_pods_basicos.sh`: Namespace declarativo, Pod suelto, inspección con `get -o wide`/`describe`, aislamiento por namespace y **mortalidad**: borrado un Pod sin controlador, nadie lo reemplaza.
* `03_lab_ciclo_de_vida_pod.sh`: Fases del Pod (`Succeeded`, `Failed`, `CrashLoopBackOff`), `restartPolicy` inmutable, `Last State` y `kubectl logs --previous`.
* `04_lab_viaje_del_pod_events_y_logs.sh`: El viaje `Scheduled → Pulling → Pulled → Created → Started` en eventos, troubleshooting de `ErrImagePull`/`ImagePullBackOff` y corrección con `kubectl set image`.
* `05_lab_pod_vs_deployment_selfhealing.sh`: Jerarquía `Deployment → ReplicaSet → Pod`, auto-reparación al borrar Pods, contraste con el Pod suelto y escalado sin crear un ReplicaSet nuevo.
* `06_lab_dryrun_y_manifiestos.sh`: Diferencias entre `--dry-run=client` y `server`, validación sin persistencia, `kubectl diff` y aplicación real de manifiestos.
* `07_lab_configmaps_secrets_y_volumenes.sh`: Creación imperativa de `Secrets`, inyección masiva con `envFrom` y montaje de `ConfigMap` como archivo con recarga en caliente.
* `08_lab_taints_y_tolerations.sh`: Aplicación de un `taint` `NoSchedule` sobre un nodo y comprobación de Pods con y sin `toleration`.
* `09_lab_requests_limits_y_qos.sh`: Requests y limits de CPU/memoria, clases QoS `Guaranteed`, `Burstable` y `BestEffort`, y fallo `OOMKilled`.
* `10_lab_nodes_affinity_y_drain.sh`: `nodeSelector`, distribución con `topologySpreadConstraints`, `cordon`/`drain` selectivo y recreación de Pods en otro nodo.
* `11_lab_services_y_networkpolicy.sh`: Service ClusterIP y políticas de red `default-deny` con una excepción por labels para un cliente permitido.
* `12_lab_mariadb_statefulset_y_pvc.sh`: MariaDB con `StatefulSet`, Service headless y `PersistentVolumeClaim`; persistencia de datos al recrear el Pod. Incluye diagnóstico de errores de binding PV/PVC (paths, selectores, capacidad, modos de acceso, SELinux/AppArmor).
* `13_lab_hpa_carga_simulada.sh`: HPA `autoscaling/v2` (min 1 / max 5, target 50% CPU) sobre `hpa-example`, métricas con metrics-server y escalamiento real con carga de BusyBox.
* `14_lab_statefulset_identidad_y_dns.sh`: StatefulSet con Service headless, identidad estable por ordinal, DNS por réplica (`web-sts-N.web-headless`), PVC por réplica con `volumeClaimTemplates` y borrado en orden inverso.
* `15_lab_daemonset_agente_por_nodo.sh`: DaemonSet con `hostPath`, heartbeat por nodo, downward API (`spec.nodeName`, `status.hostIP`), `tolerations` para el nodo control-plane y borrado del DS dejando el archivo como evidencia.

### 4. **Gitea Actions** — Gitea Actions / CI-CD (`04/`)
* `00_setup_gitea_local.sh`: Stack local con Gitea 28.4.0, runner 5-dind aislado, red dedicada y credenciales ficticias fuera del repo.
* `01_lab_ci_basico_workflows_y_tests.sh`: Workflows `.gitea/workflows`, jobs, steps, triggers, permisos y tests Python.
* `02_lab_docker_build_y_push_dockerhub.sh`: Build, tags y publicación en Gitea Container Registry, con apéndice comparativo de DockerHub.
* `03_lab_docker_build_y_push_ghcr.sh`: Build, push y pull contra un `registry:2` local; comparación DockerHub/GHCR/Gitea.
* `04_lab_runners_github_hosted_y_self_hosted.sh`: Workers con `act_runner`, labels, Docker-in-Docker aislado y ejecución host controlada.
* `05_lab_gh_cli_workflows_secretos_y_variables.sh`: API de Gitea y Tea CLI para repos, runs, variables y secretos ficticios.
* `06_lab_marketplace_actions_y_supply_chain.sh`: Compatibilidad Gitea/GitHub, acciones locales, `builtin:checkout`, tags versus SHA y permisos mínimos.

### 5. **Terraform + Ansible** — Infrastructure as Code (`05/`)
Terraform y Ansible conviviendo sobre el mismo clúster.
* `01_lab_ansible_adhoc_inventario_y_playbook.sh`: Inventario estático, comandos ad-hoc (`ping`/`setup`/`file`), playbook con `assert`/`file`/`copy`/`ping`, idempotencia (`changed=0`) y `ansible-lint` — sin sudo y sin red.
* `02_lab_terraform_estado_y_provider_kubernetes.sh`: Estado de Terraform, provider de Kubernetes, ciclo `init` → `validate` → `plan` y lectura de un namespace existente con `data` source **sin aplicar nada**.
* `03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh`: Cluster por IaC sólo en plan (`crear_cluster = false`), `apply` real de **un namespace** con `prevent_destroy = true` y reuso de namespaces existentes con `data` + `for_each`.
* `04_lab_terraform_modulos_outputs_y_destruccion_segura.sh`: Módulo reutilizable (crea o reusa con `create`), outputs, `plan -destroy` como ensayo, `import` (`state rm` + `import`) y destrucción segura de lo que creó el lab.
* `05_lab_ansible_roles_plantillas_y_factos.sh`: Roles, plantillas Jinja2 con facts, e **instalación real de un paquete del sistema operativo** (`apt` + `become: true`) con verificación por `dpkg` y marca de propiedad para la limpieza.
* `06_lab_ansible_vault_idempotencia_y_lint.sh`: Variables cifradas con `ansible-vault`, bloques `block`/`rescue`/`always`, idempotencia estricta (`changed=0`) y lint con perfil `production`.
* `07_lab_generar_proyecto_ansible_debian.sh`: Proyecto completo con roles (`debian_hardening` y `taskflow_deploy`), plantillas Jinja2 con *Ansible Facts*, cifrado con `ansible-vault`, `ansible-lint` e idempotencia (`changed=0`). El hardening (ufw, fail2ban, `PermitRootLogin no`) se saltea con `connection=local`, así que no toca el sistema real.
* `08_lab_terraform_docker_ansible_ssh.sh`: Integración completa **Terraform → Docker → Ansible → SSH**: `kreuzwerker/docker` crea un contenedor `python:3.12-slim` **sin ssh**, Ansible entra por `community.docker.docker` (`docker exec`) para instalar `openssh-server`, crear el usuario, copiar la clave con `ansible.posix.authorized_key` y arrancar `sshd` a mano (no hay systemd), y desde el host se entra por SSH al puerto publicado para escribir `entramos desde docker` en `/tmp/mensaje`. Idempotencia (`changed=0`) y `terraform destroy` en el cleanup.
* `09_lab_terraform_variables_y_propagacion_a_ansible.sh`: La misma integración **parametrizada por fichero de variables**: `iac/lab.tfvars` es el único sitio editable (nombre, imagen, puerto, bind, usuario, mensaje y labels), cada variable declara tipo, descripción y `validation` (prohíbe `0.0.0.0` y puertos < 1024), y los `output` de Terraform se **propagan** al inventario y al playbook de Ansible que finalmente configuran el contenedor. Verificación de que tfvars, outputs, archivos y contenedor real dicen lo mismo.
* `10_lab_iac_gitea_actions_pipeline.sh`: El mismo ejercicio como **pipeline en Gitea Actions**: `workflow_dispatch`, toolchain efímero (terraform + ansible), plan/apply con `-var-file`, propagación de outputs a inventory.yml, ansible×2 (changed=5 → changed=0), SSH con clave del job, destroy `always()`, y repo remoto creado/borrado opt-in. Inducción a pipelines de IaC reales.
* `11_lab_iac_gitea_actions_k8s_nginx.sh`: **Pipeline en Gitea Actions con Terraform + Ansible → k8s**: Terraform (kubernetes provider) crea namespace + deployment nginx + service NodePort en k3d, `propagar.sh` escribe outputs a `$GITHUB_ENV`, Ansible espera el Deployment y escribe `index.html` ("hola mundo desde iac con cicd!") via `kubectl exec`, verificación del mensaje en el pod, destroy `always()` y barrido por label. Toolchain efímero (terraform + kubectl + ansible + colecciones k8s) y kubeconfig ajustado al gateway del runner.

### 6. **Helm + GitOps** — Helm y GitOps (`06/`)
* `00_helm_intro_y_repo.sh`: **Intro a Helm**: qué es, parametrización básica, precedencia de values (defaults < `-f` < `--set`), chart mínimo con errores a corregir, empaquetado, push/pull al registry **OCI de Gitea** (`--plain-http`).
* `01_lab_helm_chart_lint_template_install_rollback.sh`: Anatomía de un chart (Chart.yaml, values, templates, helpers), `helm lint`, `template` sin instalar, `install`, `upgrade` y `rollback` con historial de revisiones.
* `02_lab_helm_dependencias_hooks_y_test.sh`: Subcharts locales, `condition` para activarlos, hooks `pre-install`/`post-install`/`pre-delete` y `helm test` como verificación del release.
* `03_lab_helm_values_schema_y_secretos.sh`: Precedencia de values (`--set` > `-f` > `values.yaml` > subchart), validación con `values.schema.json` y secretos cifrados fuera del chart.
* `04_lab_gitops_argocd_sync_drift_selfheal.sh`: ArgoCD sin `server`, `Application` con auto-sync, drift manual contra el estado en Git, self-heal y `prune`.
* `05_lab_gitops_kustomize_applicationset_rollback.sh`: Kustomize con base y overlays `dev`/`prod`, `ApplicationSet`, y rollback por `git revert` en vez de tocar el clúster a mano.

### 7. **Vault + External Secrets** — HashiCorp Vault (`07/`)
* `01_lab_vault_configuracion_servidor.sh`: `config.hcl` línea por línea, `operator init` (5 shares / threshold 3), desellado por API, motores `kv-v2` independientes, versionado, soft delete/undelete/destroy y métricas.
* `02_lab_vault_sellado_desellado_rekey.sh`: La barrier (un Vault sellado no entrega nada ni con root token), desellado incremental con share repetida que no suma, **rekey** que invalida las llaves viejas y **auto-unseal** `seal "transit"` contra un segundo Vault.
* `03_lab_external_secrets_vault.sh`: Vault en Kubernetes y **External Secrets Operator**: `SecretStore`, `ExternalSecret`, rotación automática por `refreshInterval`, fallas por token inválido o Vault sellado, `ClusterSecretStore` y `creationPolicy: Orphan`.

### 8. **Proyecto Integrador** — Proyecto integrador (`08/`)
* `00_setup_entorno_integrador.sh`: Verifica toolchain, clúster k3d con `ingressClass traefik` y registry local; hace **alcanzable el registry desde los nodos** (red `k3d-tf-lab` + `certs.d` HTTP) y comprueba un pull real con `crictl`.
* `01_lab_ci_gitea_actions.sh`: Workflow de CI en Gitea Actions con tres jobs (backend, audit, frontend), tests reales con pytest, caché y matriz de versiones; el runner ejecuta sobre el repo `taskflow-cicd-08-ci`.
* `02_lab_build_push_registry.sh`: Build multi-stage de las tres imágenes, **tag inmutable por SHA** (no `latest`), verificación de digest y **pull real** del registry; medición de tamaños y `.dockerignore`.
* `03_lab_despliegue_k8s.sh`: Namespace, ConfigMap y Secret separados, MariaDB en StatefulSet con PVC, Deployments con probes (`/health/ready` vs `/health/live`), Services y rolling update con `maxUnavailable: 0`; el flujo real se prueba por `port-forward`.
* `04_lab_ingress_microservicios.sh`: Ingress con `ingressClassName: traefik`, enrutado por host y por **path** (`/` → frontend, `/audit` → audit-worker) con `Middleware stripPrefix`, verificación de 404 en host ajeno.
* `05_lab_helm_gitops.sh`: Chart Helm con overlays dev/prod, instalación adoptando recursos vivos (`--take-ownership --force-conflicts`), `rollback`, y entrega por **ArgoCD**: sync, drift y self-heal.

### 9. **Observabilidad** — Observabilidad (`09/`)
Va al final: es el módulo más pesado y necesita 8 GB de RAM.
* `01_lab_metricas_prometheus_y_caos.sh`: Instrumentación Python con Counter/Histogram y logs JSON, scraping real, tráfico controlado, PromQL/LogQL y alerta en Alertmanager.
* `02_lab_servicemonitor_y_descubrimiento.sh`: Descubrimiento de objetivos con `ServiceMonitor`, endpoints, targets activos y métrica `up`.
* `03_lab_promql_recording_rules_y_slo.sh`: Recording rules, tasas de requests/errores, SLO y consumo de error budget con PromQL.
* `04_lab_alertmanager_rutas_silencios_e_inhibicion.sh`: Ruteo y agrupación en Alertmanager, silencios acotados e inhibición entre alertas.
* `05_lab_loki_logql_y_metricas_de_logs.sh`: Logs JSON, filtros LogQL, campos parseados y métricas derivadas de logs en Loki.
* `06_lab_grafana_dashboards_como_codigo.sh`: Dashboards provisionados como código mediante ConfigMaps y sidecar de Grafana.
* `07_lab_opentelemetry_trazas_y_tempo.sh`: Spans y trazas con OpenTelemetry, exportación OTLP a Tempo y consulta por `trace_id`.
