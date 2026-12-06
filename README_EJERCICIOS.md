# Batería de Laboratorios Hands-On Generables por Bash (`devops-taskflow`)

Cada script de la carpeta `scripts/` crea automáticamente un entorno aislado en `/tmp/lab-*` con archivos reales, errores intencionales o configuraciones listos para practicar sobre **Debian 12**.

## Índice de Scripts Generadores

### 1. Git Mastery (`scripts/01_git/`)
* `01_setup_conflictos_rebase.sh`: Genera un conflicto real en `database.py` entre pool de conexiones y timeouts, más un commit `wip:` para limpiar con `git rebase -i`.
* `02_rescate_reflog_y_hooks.sh`: Simula pérdida de código tras `git reset --hard` para rescatar con `git reflog` e instala un `pre-commit` hook que bloquea secretos.

### 2. Docker & Compose (`scripts/02_docker/`)
* `01_lab_volumenes_y_persistencia.sh`: Práctica de volúmenes nombrados, *bind mounts* de inicialización SQL, destrucción de contenedor sin pérdida de datos y `mariadb-dump`.
* `02_lab_multistage_optimizacion.sh`: Comparativa entre un `Dockerfile.bad` pesado/root y la construcción de un `Dockerfile.good` Multi-Stage con entorno virtual y `USER 1001`.
* `03_lab_redes_aisladas_compose.sh`: Diagnóstico de *race condition* al arrancar API + MariaDB, aislamiento con `internal: true` y `healthcheck.sh`.

### 3. Kubernetes (`scripts/03_kubernetes/`)
* `01_lab_pods_deployments_estrategias.sh`: Inspección de Pods, `RollingUpdate`, simulación de fallo con `rollout undo` y despliegue **Canary** (75% v1 / 25% v2).
* `02_lab_sondas_probes_y_recursos.sh`: Demostración práctica en vivo de `startupProbe` (arranque lento 15s), `readinessProbe` (quita el Pod del Service sin reiniciar) y `livenessProbe` (reinicia el Pod ante deadlock).
* `03_lab_configmaps_secrets_y_volumenes.sh`: Creación imperativa de `Secrets`, inyección masiva con `envFrom` y montaje de `ConfigMap` como archivo con recarga en caliente.
* `04_lab_dryrun_y_manifiestos.sh`: Diferencias entre `--dry-run=client` y `server`, validación sin persistencia, `kubectl diff` y aplicación real de manifiestos.
* `05_lab_taints_y_tolerations.sh`: Aplicación de un `taint` `NoSchedule` sobre un nodo y comprobación de Pods con y sin `toleration`.
* `06_lab_requests_limits_y_qos.sh`: Requests y limits de CPU/memoria, clases QoS `Guaranteed`, `Burstable` y `BestEffort`, y fallo `OOMKilled`.
* `07_lab_nodes_affinity_y_drain.sh`: `nodeSelector`, distribución con `topologySpreadConstraints`, `cordon`/`drain` selectivo y recreación de Pods en otro nodo.
* `08_lab_services_y_networkpolicy.sh`: Service ClusterIP y políticas de red `default-deny` con una excepción por labels para un cliente permitido.
* `09_lab_mariadb_statefulset_y_pvc.sh`: MariaDB con `StatefulSet`, Service headless y `PersistentVolumeClaim`; persistencia de datos al recrear el Pod.

### 11. Observabilidad (`scripts/11_observabilidad/`)
* `01_lab_metricas_prometheus_y_caos.sh`: Instrumentación Python con Counter/Histogram y logs JSON, scraping real, tráfico controlado, PromQL/LogQL y alerta en Alertmanager.
* `02_lab_servicemonitor_y_descubrimiento.sh`: Descubrimiento de objetivos con `ServiceMonitor`, endpoints, targets activos y métrica `up`.
* `03_lab_promql_recording_rules_y_slo.sh`: Recording rules, tasas de requests/errores, SLO y consumo de error budget con PromQL.
* `04_lab_alertmanager_rutas_silencios_e_inhibicion.sh`: Ruteo y agrupación en Alertmanager, silencios acotados e inhibición entre alertas.
* `05_lab_loki_logql_y_metricas_de_logs.sh`: Logs JSON, filtros LogQL, campos parseados y métricas derivadas de logs en Loki.
* `06_lab_grafana_dashboards_como_codigo.sh`: Dashboards provisionados como código mediante ConfigMaps y sidecar de Grafana.
* `07_lab_opentelemetry_trazas_y_tempo.sh`: Spans y trazas con OpenTelemetry, exportación OTLP a Tempo y consulta por `trace_id`.

### 5. Ansible (`scripts/05_ansible/`)
* `01_lab_generar_proyecto_ansible_debian.sh`: Crea una estructura completa de Roles (`debian_hardening` y `taskflow_deploy`), plantillas Jinja2 con *Ansible Facts*, cifrado con `ansible-vault`, validación con `ansible-lint` y prueba de idempotencia (`changed=0`).

### 6. Gitea Actions / CI-CD (`scripts/06_cicd/`)
* `00_setup_gitea_local.sh`: Stack local con Gitea 28.4.0, runner 5-dind aislado, red dedicada y credenciales ficticias fuera del repo.
* `01_lab_ci_basico_workflows_y_tests.sh`: Workflows `.gitea/workflows`, jobs, steps, triggers, permisos y tests Python.
* `02_lab_docker_build_y_push_dockerhub.sh`: Build, tags y publicación en Gitea Container Registry, con apéndice comparativo de DockerHub.
* `03_lab_docker_build_y_push_ghcr.sh`: Build, push y pull contra un `registry:2` local; comparación DockerHub/GHCR/Gitea.
* `04_lab_runners_github_hosted_y_self_hosted.sh`: Workers con `act_runner`, labels, Docker-in-Docker aislado y ejecución host controlada.
* `05_lab_gh_cli_workflows_secretos_y_variables.sh`: API de Gitea y Tea CLI para repos, runs, variables y secretos ficticios.
* `06_lab_marketplace_actions_y_supply_chain.sh`: Compatibilidad Gitea/GitHub, acciones locales, `builtin:checkout`, tags versus SHA y permisos mínimos.

### 7. Infrastructure as Code (`scripts/07_infraascode/`)
* `01_lab_ansible_adhoc_inventario_y_playbook.sh`: Inventario estático, comandos ad-hoc (`ping`/`setup`/`file`), playbook con `assert`/`file`/`copy`/`ping`, idempotencia (`changed=0`) y `ansible-lint` — sin sudo y sin red.
* `02_lab_terraform_estado_y_provider_kubernetes.sh`: Estado de Terraform, provider de Kubernetes, ciclo `init` → `validate` → `plan` y lectura de un namespace existente con `data` source **sin aplicar nada**.
* `03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh`: Cluster por IaC sólo en plan (`crear_cluster = false`), `apply` real de **un namespace** con `prevent_destroy = true` y reuso de namespaces existentes con `data` + `for_each`.
* `04_lab_terraform_modulos_outputs_y_destruccion_segura.sh`: Módulo reutilizable (crea o reusa con `create`), outputs, `plan -destroy` como ensayo, `import` (`state rm` + `import`) y destrucción segura de lo que creó el lab.
* `05_lab_ansible_roles_plantillas_y_factos.sh`: Roles, plantillas Jinja2 con facts, e **instalación real de un paquete del sistema operativo** (`apt` + `become: true`) con verificación por `dpkg` y marca de propiedad para la limpieza.
* `06_lab_ansible_vault_idempotencia_y_lint.sh`: Variables cifradas con `ansible-vault`, bloques `block`/`rescue`/`always`, idempotencia estricta (`changed=0`) y lint con perfil `production`.

### 8. Helm y GitOps (`scripts/08_helm_gitops/`)
* `01_lab_helm_chart_lint_template_install_rollback.sh`: Anatomía de un chart (Chart.yaml, values, templates, helpers), `helm lint`, `template` sin instalar, `install`, `upgrade` y `rollback` con historial de revisiones.
* `02_lab_helm_dependencias_hooks_y_test.sh`: Subcharts locales, `condition` para activarlos, hooks `pre-install`/`post-install`/`pre-delete` y `helm test` como verificación del release.
* `03_lab_helm_values_schema_y_secretos.sh`: Precedencia de values (`--set` > `-f` > `values.yaml` > subchart), validación con `values.schema.json` y secretos cifrados fuera del chart.
* `04_lab_gitops_argocd_sync_drift_selfheal.sh`: ArgoCD sin `server`, `Application` con auto-sync, drift manual contra el estado en Git, self-heal y `prune`.
* `05_lab_gitops_kustomize_applicationset_rollback.sh`: Kustomize con base y overlays `dev`/`prod`, `ApplicationSet`, y rollback por `git revert` en vez de tocar el clúster a mano.

### 9. HashiCorp Vault (`scripts/09_hashicorp_vault/`)
* `01_lab_vault_configuracion_servidor.sh`: `config.hcl` línea por línea, `operator init` (5 shares / threshold 3), desellado por API, motores `kv-v2` independientes, versionado, soft delete/undelete/destroy y métricas.
* `02_lab_vault_sellado_desellado_rekey.sh`: La barrier (un Vault sellado no entrega nada ni con root token), desellado incremental con share repetida que no suma, **rekey** que invalida las llaves viejas y **auto-unseal** `seal "transit"` contra un segundo Vault.
* `03_lab_external_secrets_vault.sh`: Vault en Kubernetes y **External Secrets Operator**: `SecretStore`, `ExternalSecret`, rotación automática por `refreshInterval`, fallas por token inválido o Vault sellado, `ClusterSecretStore` y `creationPolicy: Orphan`.

### 10. Proyecto integrador (`scripts/10_app_integrador/`)
* `00_setup_entorno_integrador.sh`: Verifica toolchain, clúster k3d con `ingressClass traefik` y registry local; hace **alcanzable el registry desde los nodos** (red `k3d-tf-lab` + `certs.d` HTTP) y comprueba un pull real con `crictl`.
* `01_lab_ci_gitea_actions.sh`: Workflow de CI en Gitea Actions con tres jobs (backend, audit, frontend), tests reales con pytest, caché y matriz de versiones; el runner ejecuta sobre el repo `taskflow-cicd-10-ci`.
* `02_lab_build_push_registry.sh`: Build multi-stage de las tres imágenes, **tag inmutable por SHA** (no `latest`), verificación de digest y **pull real** del registry; medición de tamaños y `.dockerignore`.
* `03_lab_despliegue_k8s.sh`: Namespace, ConfigMap y Secret separados, MariaDB en StatefulSet con PVC, Deployments con probes (`/health/ready` vs `/health/live`), Services y rolling update con `maxUnavailable: 0`; el flujo real se prueba por `port-forward`.
* `04_lab_ingress_microservicios.sh`: Ingress con `ingressClassName: traefik`, enrutado por host y por **path** (`/` → frontend, `/audit` → audit-worker) con `Middleware stripPrefix`, verificación de 404 en host ajeno.
* `05_lab_helm_gitops.sh`: Chart Helm con overlays dev/prod, instalación adoptando recursos vivos (`--take-ownership --force-conflicts`), `rollback`, y entrega por **ArgoCD**: sync, drift y self-heal.
