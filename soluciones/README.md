# Soluciones de los laboratorios (`devops-taskflow`)

Un archivo `.md` por cada script generador de la carpeta `scripts/`, más su
**respuesta ejecutable** (`.answers.sh`) y su **script de limpieza**.

## Estructura

```
scripts/    <mod>/<NN_n>.sh          ← genera el escenario en /tmp/lab-*
soluciones/ <mod>/<NN_n>.md          ← respuesta explicada con comandos y salida esperada
soluciones/ <mod>/<NN_n>.answers.sh   ← la misma respuesta, ejecutable y auto-verificable
cleanup/    <mod>/<NN_n>.cleanup.sh   ← borra SOLO el escenario de ese ejercicio
```

## Cómo usarlo

```bash
# 1) generar el escenario
bash scripts/01_git/03_stash_worktree_flujo_paralelo.sh

# 2) resolver a mano siguiendo el .md, o ver la respuesta completa:
bash soluciones/01_git/03_stash_worktree_flujo_paralelo.answers.sh

# 3) limpiar cuando terminás
bash cleanup/01_git/03_stash_worktree_flujo_paralelo.cleanup.sh
```

> Los `.answers.sh` son no interactivos y terminan con un checklist de verificaciones
> (exit code `0` = todo OK). Si el escenario no existe, corrigen el setup solos.

## Índice

### 1. Git Mastery — `scripts/01_git/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_setup_conflictos_rebase.sh` | [01_setup_conflictos_rebase.md](01_git/01_setup_conflictos_rebase.md) | [answers](01_git/01_setup_conflictos_rebase.answers.sh) | [cleanup](../cleanup/01_git/01_setup_conflictos_rebase.cleanup.sh) |
| 02 | `02_rescate_reflog_y_hooks.sh` | [02_rescate_reflog_y_hooks.md](01_git/02_rescate_reflog_y_hooks.md) | [answers](01_git/02_rescate_reflog_y_hooks.answers.sh) | [cleanup](../cleanup/01_git/02_rescate_reflog_y_hooks.cleanup.sh) |
| 03 | `03_stash_worktree_flujo_paralelo.sh` | [03_stash_worktree_flujo_paralelo.md](01_git/03_stash_worktree_flujo_paralelo.md) | [answers](01_git/03_stash_worktree_flujo_paralelo.answers.sh) | [cleanup](../cleanup/01_git/03_stash_worktree_flujo_paralelo.cleanup.sh) |
| 04 | `04_cherry_pick_revert_integracion.sh` | [04_cherry_pick_revert_integracion.md](01_git/04_cherry_pick_revert_integracion.md) | [answers](01_git/04_cherry_pick_revert_integracion.answers.sh) | [cleanup](../cleanup/01_git/04_cherry_pick_revert_integracion.cleanup.sh) |
| 05 | `05_bisect_regresion_y_versionado.sh` | [05_bisect_regresion_y_versionado.md](01_git/05_bisect_regresion_y_versionado.md) | [answers](01_git/05_bisect_regresion_y_versionado.answers.sh) | [cleanup](../cleanup/01_git/05_bisect_regresion_y_versionado.cleanup.sh) |
| 06 | `06_remoto_rebase_y_force_with_lease.sh` | [06_remoto_rebase_y_force_with_lease.md](01_git/06_remoto_rebase_y_force_with_lease.md) | [answers](01_git/06_remoto_rebase_y_force_with_lease.answers.sh) | [cleanup](../cleanup/01_git/06_remoto_rebase_y_force_with_lease.cleanup.sh) |

### 2. Docker & Compose — `scripts/02_docker/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_volumenes_y_persistencia.sh` | [01_lab_volumenes_y_persistencia.md](02_docker/01_lab_volumenes_y_persistencia.md) | [answers](02_docker/01_lab_volumenes_y_persistencia.answers.sh) | [cleanup](../cleanup/02_docker/01_lab_volumenes_y_persistencia.cleanup.sh) |
| 02 | `02_lab_multistage_optimizacion.sh` | [02_lab_multistage_optimizacion.md](02_docker/02_lab_multistage_optimizacion.md) | [answers](02_docker/02_lab_multistage_optimizacion.answers.sh) | [cleanup](../cleanup/02_docker/02_lab_multistage_optimizacion.cleanup.sh) |
| 03 | `03_lab_redes_aisladas_compose.sh` | [03_lab_redes_aisladas_compose.md](02_docker/03_lab_redes_aisladas_compose.md) | [answers](02_docker/03_lab_redes_aisladas_compose.answers.sh) | [cleanup](../cleanup/02_docker/03_lab_redes_aisladas_compose.cleanup.sh) |
| 04 | `04_lab_save_load_y_export_import.sh` | [04_lab_save_load_y_export_import.md](02_docker/04_lab_save_load_y_export_import.md) | [answers](02_docker/04_lab_save_load_y_export_import.answers.sh) | [cleanup](../cleanup/02_docker/04_lab_save_load_y_export_import.cleanup.sh) |
| 05 | `05_lab_registry_privado_push_pull.sh` | [05_lab_registry_privado_push_pull.md](02_docker/05_lab_registry_privado_push_pull.md) | [answers](02_docker/05_lab_registry_privado_push_pull.answers.sh) | [cleanup](../cleanup/02_docker/05_lab_registry_privado_push_pull.cleanup.sh) |
| 06 | `06_lab_variables_entorno_e_env_file.sh` | [06_lab_variables_entorno_e_env_file.md](02_docker/06_lab_variables_entorno_e_env_file.md) | [answers](02_docker/06_lab_variables_entorno_e_env_file.answers.sh) | [cleanup](../cleanup/02_docker/06_lab_variables_entorno_e_env_file.cleanup.sh) |
| 07 | `07_lab_build_args_labels_y_cache.sh` | [07_lab_build_args_labels_y_cache.md](02_docker/07_lab_build_args_labels_y_cache.md) | [answers](02_docker/07_lab_build_args_labels_y_cache.answers.sh) | [cleanup](../cleanup/02_docker/07_lab_build_args_labels_y_cache.cleanup.sh) |
| 08 | `08_lab_healthcheck_restart_y_diagnostico.sh` | [08_lab_healthcheck_restart_y_diagnostico.md](02_docker/08_lab_healthcheck_restart_y_diagnostico.md) | [answers](02_docker/08_lab_healthcheck_restart_y_diagnostico.answers.sh) | [cleanup](../cleanup/02_docker/08_lab_healthcheck_restart_y_diagnostico.cleanup.sh) |
| 09 | `09_lab_logs_rotacion_y_stats.sh` | [09_lab_logs_rotacion_y_stats.md](02_docker/09_lab_logs_rotacion_y_stats.md) | [answers](02_docker/09_lab_logs_rotacion_y_stats.answers.sh) | [cleanup](../cleanup/02_docker/09_lab_logs_rotacion_y_stats.cleanup.sh) |

> Los 9 `.answers.sh` de este módulo fueron ejecutados de punta a punta en el host
> (daemon Docker real). Todos los recursos usan prefijo `tf-lab-*` o nombres propios
> del ejercicio, y puertos altos (18080/18081/18090) para no pisar servicios del host.

### 3. Kubernetes — `scripts/03_kubernetes/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_pods_deployments_estrategias.sh` | [01_lab_pods_deployments_estrategias.md](03_kubernetes/01_lab_pods_deployments_estrategias.md) | [answers](03_kubernetes/01_lab_pods_deployments_estrategias.answers.sh) | [cleanup](../cleanup/03_kubernetes/01_lab_pods_deployments_estrategias.cleanup.sh) |
| 02 | `02_lab_sondas_probes_y_recursos.sh` | [02_lab_sondas_probes_y_recursos.md](03_kubernetes/02_lab_sondas_probes_y_recursos.md) | [answers](03_kubernetes/02_lab_sondas_probes_y_recursos.answers.sh) | [cleanup](../cleanup/03_kubernetes/02_lab_sondas_probes_y_recursos.cleanup.sh) |
| 03 | `03_lab_configmaps_secrets_y_volumenes.sh` | [03_lab_configmaps_secrets_y_volumenes.md](03_kubernetes/03_lab_configmaps_secrets_y_volumenes.md) | [answers](03_kubernetes/03_lab_configmaps_secrets_y_volumenes.answers.sh) | [cleanup](../cleanup/03_kubernetes/03_lab_configmaps_secrets_y_volumenes.cleanup.sh) |
| 04 | `04_lab_dryrun_y_manifiestos.sh` | [04_lab_dryrun_y_manifiestos.md](03_kubernetes/04_lab_dryrun_y_manifiestos.md) | [answers](03_kubernetes/04_lab_dryrun_y_manifiestos.answers.sh) | [cleanup](../cleanup/03_kubernetes/04_lab_dryrun_y_manifiestos.cleanup.sh) |
| 05 | `05_lab_taints_y_tolerations.sh` | [05_lab_taints_y_tolerations.md](03_kubernetes/05_lab_taints_y_tolerations.md) | [answers](03_kubernetes/05_lab_taints_y_tolerations.answers.sh) | [cleanup](../cleanup/03_kubernetes/05_lab_taints_y_tolerations.cleanup.sh) |
| 06 | `06_lab_requests_limits_y_qos.sh` | [06_lab_requests_limits_y_qos.md](03_kubernetes/06_lab_requests_limits_y_qos.md) | [answers](03_kubernetes/06_lab_requests_limits_y_qos.answers.sh) | [cleanup](../cleanup/03_kubernetes/06_lab_requests_limits_y_qos.cleanup.sh) |
| 07 | `07_lab_nodes_affinity_y_drain.sh` | [07_lab_nodes_affinity_y_drain.md](03_kubernetes/07_lab_nodes_affinity_y_drain.md) | [answers](03_kubernetes/07_lab_nodes_affinity_y_drain.answers.sh) | [cleanup](../cleanup/03_kubernetes/07_lab_nodes_affinity_y_drain.cleanup.sh) |
| 08 | `08_lab_services_y_networkpolicy.sh` | [08_lab_services_y_networkpolicy.md](03_kubernetes/08_lab_services_y_networkpolicy.md) | [answers](03_kubernetes/08_lab_services_y_networkpolicy.answers.sh) | [cleanup](../cleanup/03_kubernetes/08_lab_services_y_networkpolicy.cleanup.sh) |
| 09 | `09_lab_mariadb_statefulset_y_pvc.sh` | [09_lab_mariadb_statefulset_y_pvc.md](03_kubernetes/09_lab_mariadb_statefulset_y_pvc.md) | [answers](03_kubernetes/09_lab_mariadb_statefulset_y_pvc.answers.sh) | [cleanup](../cleanup/03_kubernetes/09_lab_mariadb_statefulset_y_pvc.cleanup.sh) |
| 10 | `10_lab_agregar_nodo_k3d.sh` | [10_lab_agregar_nodo_k3d.md](03_kubernetes/10_lab_agregar_nodo_k3d.md) | [answers](03_kubernetes/10_lab_agregar_nodo_k3d.answers.sh) | [cleanup](../cleanup/03_kubernetes/10_lab_agregar_nodo_k3d.cleanup.sh) |

> Los 9 `.answers.sh` fueron ejecutados de punta a punta en un clúster k3d con K3s
> `v1.35.5+k3s1`. Los 9 cleanups también fueron probados dos veces consecutivas para
> verificar borrado completo e idempotencia; después se regeneraron los labs desde cero.
> Los ejercicios nodales usan taints/labels propios y un drain limitado por selector.

### 4. Observabilidad — `scripts/04_observabilidad/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_metricas_prometheus_y_caos.sh` | [01_lab_metricas_prometheus_y_caos.md](04_observabilidad/01_lab_metricas_prometheus_y_caos.md) | [answers](04_observabilidad/01_lab_metricas_prometheus_y_caos.answers.sh) | [cleanup](../cleanup/04_observabilidad/01_lab_metricas_prometheus_y_caos.cleanup.sh) |
| 02 | `02_lab_servicemonitor_y_descubrimiento.sh` | [02_lab_servicemonitor_y_descubrimiento.md](04_observabilidad/02_lab_servicemonitor_y_descubrimiento.md) | [answers](04_observabilidad/02_lab_servicemonitor_y_descubrimiento.answers.sh) | [cleanup](../cleanup/04_observabilidad/02_lab_servicemonitor_y_descubrimiento.cleanup.sh) |
| 03 | `03_lab_promql_recording_rules_y_slo.sh` | [03_lab_promql_recording_rules_y_slo.md](04_observabilidad/03_lab_promql_recording_rules_y_slo.md) | [answers](04_observabilidad/03_lab_promql_recording_rules_y_slo.answers.sh) | [cleanup](../cleanup/04_observabilidad/03_lab_promql_recording_rules_y_slo.cleanup.sh) |
| 04 | `04_lab_alertmanager_rutas_silencios_e_inhibicion.sh` | [04_lab_alertmanager_rutas_silencios_e_inhibicion.md](04_observabilidad/04_lab_alertmanager_rutas_silencios_e_inhibicion.md) | [answers](04_observabilidad/04_lab_alertmanager_rutas_silencios_e_inhibicion.answers.sh) | [cleanup](../cleanup/04_observabilidad/04_lab_alertmanager_rutas_silencios_e_inhibicion.cleanup.sh) |
| 05 | `05_lab_loki_logql_y_metricas_de_logs.sh` | [05_lab_loki_logql_y_metricas_de_logs.md](04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.md) | [answers](04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.answers.sh) | [cleanup](../cleanup/04_observabilidad/05_lab_loki_logql_y_metricas_de_logs.cleanup.sh) |
| 06 | `06_lab_grafana_dashboards_como_codigo.sh` | [06_lab_grafana_dashboards_como_codigo.md](04_observabilidad/06_lab_grafana_dashboards_como_codigo.md) | [answers](04_observabilidad/06_lab_grafana_dashboards_como_codigo.answers.sh) | [cleanup](../cleanup/04_observabilidad/06_lab_grafana_dashboards_como_codigo.cleanup.sh) |
| 07 | `07_lab_opentelemetry_trazas_y_tempo.sh` | [07_lab_opentelemetry_trazas_y_tempo.md](04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.md) | [answers](04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.answers.sh) | [cleanup](../cleanup/04_observabilidad/07_lab_opentelemetry_trazas_y_tempo.cleanup.sh) |

> Los 7 `.answers.sh` fueron ejecutados de punta a punta con kube-prometheus-stack,
> Loki y Tempo en el clúster k3d. Los 7 cleanups fueron probados dos veces consecutivas;
> luego se regeneraron los escenarios sin eliminar el stack compartido de `monitoring`.

### 5. Ansible — `scripts/05_ansible/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_generar_proyecto_ansible_debian.sh` | [01_lab_generar_proyecto_ansible_debian.md](05_ansible/01_lab_generar_proyecto_ansible_debian.md) | [answers](05_ansible/01_lab_generar_proyecto_ansible_debian.answers.sh) | [cleanup](../cleanup/05_ansible/01_lab_generar_proyecto_ansible_debian.cleanup.sh) |
| 02 | `02_lab_blocks_rescue_y_always.sh` | [02_lab_blocks_rescue_y_always.md](05_ansible/02_lab_blocks_rescue_y_always.md) | [answers](05_ansible/02_lab_blocks_rescue_y_always.answers.sh) | [cleanup](../cleanup/05_ansible/02_lab_blocks_rescue_y_always.cleanup.sh) |
| 03 | `03_lab_construir_un_role_con_galaxy.sh` | [03_lab_construir_un_role_con_galaxy.md](05_ansible/03_lab_construir_un_role_con_galaxy.md) | [answers](05_ansible/03_lab_construir_un_role_con_galaxy.answers.sh) | [cleanup](../cleanup/05_ansible/03_lab_construir_un_role_con_galaxy.cleanup.sh) |
| 04 | `04_lab_variables_precedencia_y_registradas.sh` | [04_lab_variables_precedencia_y_registradas.md](05_ansible/04_lab_variables_precedencia_y_registradas.md) | [answers](05_ansible/04_lab_variables_precedencia_y_registradas.answers.sh) | [cleanup](../cleanup/05_ansible/04_lab_variables_precedencia_y_registradas.cleanup.sh) |
| 05 | `05_lab_check_diff_y_modo_seguro.sh` | [05_lab_check_diff_y_modo_seguro.md](05_ansible/05_lab_check_diff_y_modo_seguro.md) | [answers](05_ansible/05_lab_check_diff_y_modo_seguro.answers.sh) | [cleanup](../cleanup/05_ansible/05_lab_check_diff_y_modo_seguro.cleanup.sh) |
| 06 | `06_lab_serial_rolling_y_estrategias.sh` | [06_lab_serial_rolling_y_estrategias.md](05_ansible/06_lab_serial_rolling_y_estrategias.md) | [answers](05_ansible/06_lab_serial_rolling_y_estrategias.answers.sh) | [cleanup](../cleanup/05_ansible/06_lab_serial_rolling_y_estrategias.cleanup.sh) |

> El `.answers.sh` fue ejecutado de punta a punta con `REQUIRE_ANSIBLE_LINT=1`
> (lint `production` 0 fallas). El generador instala `ansible-core`,
> `ansible-lint` y la colección `community.general` en el venv compartido
> `devops-taskflow-tools/venvs/ansible` sólo si faltan; el cleanup no los borra.
> Los secretos se generan ya cifrados con Vault (sin texto plano) y la
> contraseña nunca se imprime.

### 6. Gitea Actions / CI-CD — `scripts/06_cicd/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_ci_basico_workflows_y_tests.sh` | [01_lab_ci_basico_workflows_y_tests.md](06_cicd/01_lab_ci_basico_workflows_y_tests.md) | [answers](06_cicd/01_lab_ci_basico_workflows_y_tests.answers.sh) | [cleanup](../cleanup/06_cicd/01_lab_ci_basico_workflows_y_tests.cleanup.sh) |
| 02 | `02_lab_docker_build_y_push_dockerhub.sh` | [02_lab_docker_build_y_push_dockerhub.md](06_cicd/02_lab_docker_build_y_push_dockerhub.md) | [answers](06_cicd/02_lab_docker_build_y_push_dockerhub.answers.sh) | [cleanup](../cleanup/06_cicd/02_lab_docker_build_y_push_dockerhub.cleanup.sh) |
| 03 | `03_lab_docker_build_y_push_ghcr.sh` | [03_lab_docker_build_y_push_ghcr.md](06_cicd/03_lab_docker_build_y_push_ghcr.md) | [answers](06_cicd/03_lab_docker_build_y_push_ghcr.answers.sh) | [cleanup](../cleanup/06_cicd/03_lab_docker_build_y_push_ghcr.cleanup.sh) |
| 04 | `04_lab_runners_github_hosted_y_self_hosted.sh` | [04_lab_runners_github_hosted_y_self_hosted.md](06_cicd/04_lab_runners_github_hosted_y_self_hosted.md) | [answers](06_cicd/04_lab_runners_github_hosted_y_self_hosted.answers.sh) | [cleanup](../cleanup/06_cicd/04_lab_runners_github_hosted_y_self_hosted.cleanup.sh) |
| 05 | `05_lab_gh_cli_workflows_secretos_y_variables.sh` | [05_lab_gh_cli_workflows_secretos_y_variables.md](06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.md) | [answers](06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh) | [cleanup](../cleanup/06_cicd/05_lab_gh_cli_workflows_secretos_y_variables.cleanup.sh) |
| 06 | `06_lab_marketplace_actions_y_supply_chain.sh` | [06_lab_marketplace_actions_y_supply_chain.md](06_cicd/06_lab_marketplace_actions_y_supply_chain.md) | [answers](06_cicd/06_lab_marketplace_actions_y_supply_chain.answers.sh) | [cleanup](../cleanup/06_cicd/06_lab_marketplace_actions_y_supply_chain.cleanup.sh) |

> Los 6 `.answers.sh` fueron ejecutados con Gitea 28.4.0 y runner 5-dind, incluidos
> workflows reales de CI y Docker. Los cleanups fueron probados dos veces consecutivas;
> Gitea, sus runners y los artefactos remotos se conservan salvo opt-in explícito.

### 7. Infrastructure as Code — `scripts/07_infraascode/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_ansible_adhoc_inventario_y_playbook.sh` | [01_lab_ansible_adhoc_inventario_y_playbook.md](07_infraascode/01_lab_ansible_adhoc_inventario_y_playbook.md) | [answers](07_infraascode/01_lab_ansible_adhoc_inventario_y_playbook.answers.sh) | [cleanup](../cleanup/07_infraascode/01_lab_ansible_adhoc_inventario_y_playbook.cleanup.sh) |
| 02 | `02_lab_terraform_estado_y_provider_kubernetes.sh` | [02_lab_terraform_estado_y_provider_kubernetes.md](07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.md) | [answers](07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.answers.sh) | [cleanup](../cleanup/07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.cleanup.sh) |
| 03 | `03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh` | [03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.md](07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.md) | [answers](07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.answers.sh) | [cleanup](../cleanup/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.cleanup.sh) |
| 04 | `04_lab_terraform_modulos_outputs_y_destruccion_segura.sh` | [04_lab_terraform_modulos_outputs_y_destruccion_segura.md](07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.md) | [answers](07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.answers.sh) | [cleanup](../cleanup/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.cleanup.sh) |
| 05 | `05_lab_ansible_roles_plantillas_y_factos.sh` | [05_lab_ansible_roles_plantillas_y_factos.md](07_infraascode/05_lab_ansible_roles_plantillas_y_factos.md) | [answers](07_infraascode/05_lab_ansible_roles_plantillas_y_factos.answers.sh) | [cleanup](../cleanup/07_infraascode/05_lab_ansible_roles_plantillas_y_factos.cleanup.sh) |
| 06 | `06_lab_ansible_vault_idempotencia_y_lint.sh` | [06_lab_ansible_vault_idempotencia_y_lint.md](07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.md) | [answers](07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.answers.sh) | [cleanup](../cleanup/07_infraascode/06_lab_ansible_vault_idempotencia_y_lint.cleanup.sh) |

> Los 6 `.answers.sh` fueron ejecutados de punta a punta en este host. Terraform
> 1.17.3 se instala con SHA256 verificado de HashiCorp; el lab 02 nunca aplica nada,
> el 03 crea y destruye únicamente `taskflow-iac-lab` (con `prevent_destroy`,
> probado) y el 04 crea `taskflow-tf-mod-uno`. Los labs de Ansible corren en el
> venv compartido `devops-taskflow-tools/venvs/ansible`; el 05 instala el paquete
> `sl` con `become` y su cleanup sólo lo desinstala si el lab dejó su marca.
> Los cleanups fueron probados dos veces consecutivas; los destructivos de
> Kubernetes exigen `TERRAFORM_CLEANUP_CONFIRM=taskflow-infra`.
> El cluster k3d `tf-lab`, el stack de Gitea y el monitoring **no se tocan**.

### 8. Helm y GitOps — `scripts/08_helm_gitops/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_helm_chart_lint_template_install_rollback.sh` | [01_lab_helm_chart_lint_template_install_rollback.md](08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.md) | [answers](08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.answers.sh) | [cleanup](../cleanup/08_helm_gitops/01_lab_helm_chart_lint_template_install_rollback.cleanup.sh) |
| 02 | `02_lab_helm_dependencias_hooks_y_test.sh` | [02_lab_helm_dependencias_hooks_y_test.md](08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.md) | [answers](08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.answers.sh) | [cleanup](../cleanup/08_helm_gitops/02_lab_helm_dependencias_hooks_y_test.cleanup.sh) |
| 03 | `03_lab_helm_values_schema_y_secretos.sh` | [03_lab_helm_values_schema_y_secretos.md](08_helm_gitops/03_lab_helm_values_schema_y_secretos.md) | [answers](08_helm_gitops/03_lab_helm_values_schema_y_secretos.answers.sh) | [cleanup](../cleanup/08_helm_gitops/03_lab_helm_values_schema_y_secretos.cleanup.sh) |
| 04 | `04_lab_gitops_argocd_sync_drift_selfheal.sh` | [04_lab_gitops_argocd_sync_drift_selfheal.md](08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.md) | [answers](08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.answers.sh) | [cleanup](../cleanup/08_helm_gitops/04_lab_gitops_argocd_sync_drift_selfheal.cleanup.sh) |
| 05 | `05_lab_gitops_kustomize_applicationset_rollback.sh` | [05_lab_gitops_kustomize_applicationset_rollback.md](08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.md) | [answers](08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.answers.sh) | [cleanup](../cleanup/08_helm_gitops/05_lab_gitops_kustomize_applicationset_rollback.cleanup.sh) |

> Los 5 `.answers.sh` fueron ejecutados de punta a punta contra el clúster k3d
> `tf-lab`. ArgoCD se instala **sin `server`** (sin UI/API) y se verifica por los
> CRDs con `kubectl`; el `AppProject default` que crearía el server se crea a mano.
> Los labs 04–05 necesitan que ArgoCD alcance Gitea: los generadores conectan
> `taskflow-gitea-server` a la red `k3d-tf-lab` y **leen la IP en cada corrida**
> (no está hardcodeada). El cleanup del 04 borra los CRDs de ArgoCD (cluster-scoped,
> sobreviven al `helm uninstall`); el del 05 no desinstala ArgoCD porque lo comparte.
> El monitoring **no se toca**.

### 9. HashiCorp Vault — `scripts/09_hashicorp_vault/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_vault_configuracion_servidor.sh` | [01_lab_vault_configuracion_servidor.md](09_hashicorp_vault/01_lab_vault_configuracion_servidor.md) | [answers](09_hashicorp_vault/01_lab_vault_configuracion_servidor.answers.sh) | [cleanup](../cleanup/09_hashicorp_vault/01_lab_vault_configuracion_servidor.cleanup.sh) |
| 02 | `02_lab_vault_sellado_desellado_rekey.sh` | [02_lab_vault_sellado_desellado_rekey.md](09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.md) | [answers](09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.answers.sh) | [cleanup](../cleanup/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.cleanup.sh) |
| 03 | `03_lab_external_secrets_vault.sh` | [03_lab_external_secrets_vault.md](09_hashicorp_vault/03_lab_external_secrets_vault.md) | [answers](09_hashicorp_vault/03_lab_external_secrets_vault.answers.sh) | [cleanup](../cleanup/09_hashicorp_vault/03_lab_external_secrets_vault.cleanup.sh) |

### 10. Proyecto integrador — `scripts/10_app_integrador/`
| # | Script | Solución | Respuesta | Cleanup |
|---|---|---|---|---|
| 00 | `00_setup_entorno_integrador.sh` | [00_setup_entorno_integrador.md](10_app_integrador/00_setup_entorno_integrador.md) | [answers](10_app_integrador/00_setup_entorno_integrador.answers.sh) | — (no crea escenario) |
| 01 | `01_lab_ci_gitea_actions.sh` | [01_lab_ci_gitea_actions.md](10_app_integrador/01_lab_ci_gitea_actions.md) | [answers](10_app_integrador/01_lab_ci_gitea_actions.answers.sh) | [cleanup](../cleanup/10_app_integrador/01_lab_ci_gitea_actions.cleanup.sh) |
| 02 | `02_lab_build_push_registry.sh` | [02_lab_build_push_registry.md](10_app_integrador/02_lab_build_push_registry.md) | [answers](10_app_integrador/02_lab_build_push_registry.answers.sh) | [cleanup](../cleanup/10_app_integrador/02_lab_build_push_registry.cleanup.sh) |
| 03 | `03_lab_despliegue_k8s.sh` | [03_lab_despliegue_k8s.md](10_app_integrador/03_lab_despliegue_k8s.md) | [answers](10_app_integrador/03_lab_despliegue_k8s.answers.sh) | [cleanup](../cleanup/10_app_integrador/03_lab_despliegue_k8s.cleanup.sh) |
| 04 | `04_lab_ingress_microservicios.sh` | [04_lab_ingress_microservicios.md](10_app_integrador/04_lab_ingress_microservicios.md) | [answers](10_app_integrador/04_lab_ingress_microservicios.answers.sh) | [cleanup](../cleanup/10_app_integrador/04_lab_ingress_microservicios.cleanup.sh) |
| 05 | `05_lab_helm_gitops.sh` | [05_lab_helm_gitops.md](10_app_integrador/05_lab_helm_gitops.md) | [answers](10_app_integrador/05_lab_helm_gitops.answers.sh) | [cleanup](../cleanup/10_app_integrador/05_lab_helm_gitops.cleanup.sh) |

> El módulo 10 es el **integrador**: usa la misma `app/` del repo de punta a
> punta (CI → imagen → k8s → Ingress → Helm → GitOps). Ver el
> [README del módulo](10_app_integrador/README.md) para el orden y la limpieza
> completa.

> Los dos primeros `.answers.sh` fueron ejecutados de punta a punta: procesos locales de
> Vault 2.2.2 sobre `storage "file"`, sin cluster ni Docker. El 02 valida además
> la barrier, el desellado incremental, el rekey y el auto-unseal `transit` contra
> un segundo Vault (`edge`). Los cleanups validan cada PID por
> `/proc/<pid>/cmdline` antes de señalizar y respetan la marca
> `.taskflow-lab-owner` (se niegan a borrar un escenario ajeno). Nunca usan
> `SIGKILL` automáticamente. Borrar con `VAULT_CLEANUP_CONFIRM=taskflow-vault`
> (lab 01) o `=taskflow-vault-seal` (lab 02).
>
> El lab 03 es el que toca el clúster: instala Vault (chart 0.35.0) y
> External Secrets Operator (2.15.0) en k3d y valida el ciclo completo
> `SecretStore` → `ExternalSecret` → `Secret`, incluida la rotación y las fallas.
> Su cleanup borra los `ExternalSecret` **antes** de desinstalar ESO (si no, los
> namespaces quedan en `Terminating`) y borra los CRDs cluster-scoped.
> `VAULT_CLEANUP_CONFIRM=taskflow-vault-eso`.

---

**Nota:** `scripts/setup-debian.sh` **no** es un ejercicio, es el setup base del curso,
por lo que no tiene solución asociada.

## Limpieza

Cada ejercicio tiene su `.cleanup.sh` en `cleanup/<mod>/`.

**Política de limpieza (aplica a todos los módulos):**

- ✅ Borra **todo lo que generó ese ejercicio**, incluso si quedó fuera de su directorio
  de laboratorio (imágenes y contenedores de Docker, namespaces de k8s, secretos
  subidos a GitHub con `gh secret set`, archivos creados dentro de repos, etc.).
- ❌ **Nunca** borra el material del curso: nada de `scripts/`, `soluciones/`,
  `cleanup/` — ni ningún `.sh` ni `.md`.
- Antes de borrar, muestra **qué** va a eliminar (ruta, tamaño, contenido).
- 🌐 En CI/CD, las publicaciones externas o del servidor Gitea local (imágenes, repos,
  runs, variables y secretos) se conservan por defecto. Su eliminación requiere autenticación
  y una opción live explícita, separada de la limpieza local, documentada en cada ejercicio.
- Guarda de seguridad: si la ruta no es `/tmp/lab-*` (o la esperada por el ejercicio),
  aborta sin tocar nada.
- Deja el sistema en el estado previo: aborta `rebase`, `bisect reset`,
  `worktree remove`, `docker compose down -v`, etc.

```bash
# limpiar todo el módulo git
for c in cleanup/01_git/*.cleanup.sh; do bash "$c"; done
```

## Requisitos previos por bloque

| Bloque | Requisitos |
|---|---|
| Git | `git` (cualquier versión moderna), `python3` para los `.answers.sh` |
| Docker | `docker` + plugin `docker compose` v2 |
| Kubernetes | clúster **k3d** + `kubectl` |
| Observabilidad | clúster con kube-prometheus-stack, Grafana y Loki |
| CI/CD | GitHub CLI (`gh`) autenticado + `act` (opcional, para correr workflows local) |
| Ansible | `ansible-core`, `ansible-lint`, colección `community.general` |
| Infrastructure as Code | `kubectl` + cluster k3d (labs 03–04); Terraform se instala solo (SHA256 de HashiCorp); Ansible en el venv compartido `devops-taskflow-tools/venvs/ansible`; `sudo` sin contraseña (lab 05) |
| Helm y GitOps | clúster k3d `tf-lab` + `helm` + `kubectl`; labs 04–05 requieren el stack de Gitea del módulo 06 (`scripts/06_cicd/00_setup_gitea_local.sh`) |
| HashiCorp Vault | `curl` + `python3` + `sha256sum` (labs 01–02); `helm` + `kubectl` + clúster k3d `tf-lab` (lab 03) |
| Proyecto integrador | clúster k3d `tf-lab` con Traefik, registry local `:5000` alcanzable desde los nodos (lab 00), Gitea + runner (módulo 06), ArgoCD (módulo 08); `docker`, `kubectl`, `helm`, `k3d`, `curl`, `python3` |
