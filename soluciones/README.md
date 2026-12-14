# Soluciones de los laboratorios (`devops-taskflow`)

Un archivo `.md` por cada script generador de la carpeta `scripts/`, más su
**respuesta ejecutable** (`.answers.sh`) y su **script de limpieza**.

## Estructura

Cada módulo es una carpeta que contiene sus tres árboles:

```
01/scripts/<NN_n>.sh            ← genera el escenario en /tmp/lab-*
01/soluciones/<NN_n>.md         ← respuesta explicada, con su ascii-cinema (.cast)
01/soluciones/<NN_n>.answers.sh ← la misma respuesta, ejecutable y auto-verificable
01/cleanup/<NN_n>.cleanup.sh    ← borra SOLO el escenario de ese ejercicio
```

Los nueve módulos (`01` a `09`) usan este esquema.

## Cómo usarlo

```bash
# 1) generar el escenario
bash 01/scripts/09_stash_worktree_flujo_paralelo.sh

# 2) resolver a mano siguiendo el .md, o ver la respuesta completa:
bash 01/soluciones/09_stash_worktree_flujo_paralelo.answers.sh

# 3) limpiar cuando terminás
bash 01/cleanup/09_stash_worktree_flujo_paralelo.cleanup.sh
```

Cada solución tiene además su **ascii-cinema**: la corrida completa grabada con
asciinema, en `<mod>/soluciones/<lab>.cast`.

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 01/soluciones/09_stash_worktree_flujo_paralelo.cast
```

Para regenerarlo:

```bash
bash scripts/record-lab.sh 01 09_stash_worktree_flujo_paralelo
```

> Los `.answers.sh` son no interactivos y terminan con un checklist de verificaciones
> (exit code `0` = todo OK). Si el escenario no existe, corrigen el setup solos.

## Índice


### 1. Git y Gitea Local desde Cero — `01/scripts/`

Los ejercicios 01 a 06 cubren los cinco bloques del curso (fundamentos,
ciclo local, historial, ramas y Gitea local) más un lab de integración con
Pull Requests, rama protegida y CI en Gitea Actions. Los ejercicios 07 a 12
son los labs de maestría anteriores.

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_fundamentos_git_y_configuracion.sh` | [01_fundamentos_git_y_configuracion.md](../01/soluciones/01_fundamentos_git_y_configuracion.md) | [answers](../01/soluciones/01_fundamentos_git_y_configuracion.answers.sh) | [cleanup](../01/cleanup/01_fundamentos_git_y_configuracion.cleanup.sh) | [🎬](../01/soluciones/01_fundamentos_git_y_configuracion.cast) |
| 02 | `02_ciclo_local_staging_diff_gitignore.sh` | [02_ciclo_local_staging_diff_gitignore.md](../01/soluciones/02_ciclo_local_staging_diff_gitignore.md) | [answers](../01/soluciones/02_ciclo_local_staging_diff_gitignore.answers.sh) | [cleanup](../01/cleanup/02_ciclo_local_staging_diff_gitignore.cleanup.sh) | [🎬](../01/soluciones/02_ciclo_local_staging_diff_gitignore.cast) |
| 03 | `03_historial_amend_reset_revert_reflog_tag.sh` | [03_historial_amend_reset_revert_reflog_tag.md](../01/soluciones/03_historial_amend_reset_revert_reflog_tag.md) | [answers](../01/soluciones/03_historial_amend_reset_revert_reflog_tag.answers.sh) | [cleanup](../01/cleanup/03_historial_amend_reset_revert_reflog_tag.cleanup.sh) | [🎬](../01/soluciones/03_historial_amend_reset_revert_reflog_tag.cast) |
| 04 | `04_ramas_merge_conflictos_stash_rebase.sh` | [04_ramas_merge_conflictos_stash_rebase.md](../01/soluciones/04_ramas_merge_conflictos_stash_rebase.md) | [answers](../01/soluciones/04_ramas_merge_conflictos_stash_rebase.answers.sh) | [cleanup](../01/cleanup/04_ramas_merge_conflictos_stash_rebase.cleanup.sh) | [🎬](../01/soluciones/04_ramas_merge_conflictos_stash_rebase.cast) |
| 05 | `05_gitea_local_despliegue_y_remote.sh` | [05_gitea_local_despliegue_y_remote.md](../01/soluciones/05_gitea_local_despliegue_y_remote.md) | [answers](../01/soluciones/05_gitea_local_despliegue_y_remote.answers.sh) | [cleanup](../01/cleanup/05_gitea_local_despliegue_y_remote.cleanup.sh) | [🎬](../01/soluciones/05_gitea_local_despliegue_y_remote.cast) |
| 06 | `06_integracion_pr_proteccion_y_actions.sh` | [06_integracion_pr_proteccion_y_actions.md](../01/soluciones/06_integracion_pr_proteccion_y_actions.md) | [answers](../01/soluciones/06_integracion_pr_proteccion_y_actions.answers.sh) | [cleanup](../01/cleanup/06_integracion_pr_proteccion_y_actions.cleanup.sh) | [🎬](../01/soluciones/06_integracion_pr_proteccion_y_actions.cast) |
| 07 | `07_setup_conflictos_rebase.sh` | [07_setup_conflictos_rebase.md](../01/soluciones/07_setup_conflictos_rebase.md) | [answers](../01/soluciones/07_setup_conflictos_rebase.answers.sh) | [cleanup](../01/cleanup/07_setup_conflictos_rebase.cleanup.sh) | [🎬](../01/soluciones/07_setup_conflictos_rebase.cast) |
| 08 | `08_rescate_reflog_y_hooks.sh` | [08_rescate_reflog_y_hooks.md](../01/soluciones/08_rescate_reflog_y_hooks.md) | [answers](../01/soluciones/08_rescate_reflog_y_hooks.answers.sh) | [cleanup](../01/cleanup/08_rescate_reflog_y_hooks.cleanup.sh) | [🎬](../01/soluciones/08_rescate_reflog_y_hooks.cast) |
| 09 | `09_stash_worktree_flujo_paralelo.sh` | [09_stash_worktree_flujo_paralelo.md](../01/soluciones/09_stash_worktree_flujo_paralelo.md) | [answers](../01/soluciones/09_stash_worktree_flujo_paralelo.answers.sh) | [cleanup](../01/cleanup/09_stash_worktree_flujo_paralelo.cleanup.sh) | [🎬](../01/soluciones/09_stash_worktree_flujo_paralelo.cast) |
| 10 | `10_cherry_pick_revert_integracion.sh` | [10_cherry_pick_revert_integracion.md](../01/soluciones/10_cherry_pick_revert_integracion.md) | [answers](../01/soluciones/10_cherry_pick_revert_integracion.answers.sh) | [cleanup](../01/cleanup/10_cherry_pick_revert_integracion.cleanup.sh) | [🎬](../01/soluciones/10_cherry_pick_revert_integracion.cast) |
| 11 | `11_bisect_regresion_y_versionado.sh` | [11_bisect_regresion_y_versionado.md](../01/soluciones/11_bisect_regresion_y_versionado.md) | [answers](../01/soluciones/11_bisect_regresion_y_versionado.answers.sh) | [cleanup](../01/cleanup/11_bisect_regresion_y_versionado.cleanup.sh) | [🎬](../01/soluciones/11_bisect_regresion_y_versionado.cast) |
| 12 | `12_remoto_rebase_y_force_with_lease.sh` | [12_remoto_rebase_y_force_with_lease.md](../01/soluciones/12_remoto_rebase_y_force_with_lease.md) | [answers](../01/soluciones/12_remoto_rebase_y_force_with_lease.answers.sh) | [cleanup](../01/cleanup/12_remoto_rebase_y_force_with_lease.cleanup.sh) | [🎬](../01/soluciones/12_remoto_rebase_y_force_with_lease.cast) |

### 2. Docker & Compose — `02/scripts/`

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_lab_volumenes_y_persistencia.sh` | [01_lab_volumenes_y_persistencia.md](../02/soluciones/01_lab_volumenes_y_persistencia.md) | [answers](../02/soluciones/01_lab_volumenes_y_persistencia.answers.sh) | [cleanup](../02/cleanup/01_lab_volumenes_y_persistencia.cleanup.sh) | [🎬](../02/soluciones/01_lab_volumenes_y_persistencia.cast) |
| 02 | `02_lab_multistage_optimizacion.sh` | [02_lab_multistage_optimizacion.md](../02/soluciones/02_lab_multistage_optimizacion.md) | [answers](../02/soluciones/02_lab_multistage_optimizacion.answers.sh) | [cleanup](../02/cleanup/02_lab_multistage_optimizacion.cleanup.sh) | [🎬](../02/soluciones/02_lab_multistage_optimizacion.cast) |
| 03 | `03_lab_redes_aisladas_compose.sh` | [03_lab_redes_aisladas_compose.md](../02/soluciones/03_lab_redes_aisladas_compose.md) | [answers](../02/soluciones/03_lab_redes_aisladas_compose.answers.sh) | [cleanup](../02/cleanup/03_lab_redes_aisladas_compose.cleanup.sh) | [🎬](../02/soluciones/03_lab_redes_aisladas_compose.cast) |
| 04 | `04_lab_save_load_y_export_import.sh` | [04_lab_save_load_y_export_import.md](../02/soluciones/04_lab_save_load_y_export_import.md) | [answers](../02/soluciones/04_lab_save_load_y_export_import.answers.sh) | [cleanup](../02/cleanup/04_lab_save_load_y_export_import.cleanup.sh) | [🎬](../02/soluciones/04_lab_save_load_y_export_import.cast) |
| 05 | `05_lab_registry_privado_push_pull.sh` | [05_lab_registry_privado_push_pull.md](../02/soluciones/05_lab_registry_privado_push_pull.md) | [answers](../02/soluciones/05_lab_registry_privado_push_pull.answers.sh) | [cleanup](../02/cleanup/05_lab_registry_privado_push_pull.cleanup.sh) | [🎬](../02/soluciones/05_lab_registry_privado_push_pull.cast) |
| 06 | `06_lab_variables_entorno_e_env_file.sh` | [06_lab_variables_entorno_e_env_file.md](../02/soluciones/06_lab_variables_entorno_e_env_file.md) | [answers](../02/soluciones/06_lab_variables_entorno_e_env_file.answers.sh) | [cleanup](../02/cleanup/06_lab_variables_entorno_e_env_file.cleanup.sh) | [🎬](../02/soluciones/06_lab_variables_entorno_e_env_file.cast) |
| 07 | `07_lab_build_args_labels_y_cache.sh` | [07_lab_build_args_labels_y_cache.md](../02/soluciones/07_lab_build_args_labels_y_cache.md) | [answers](../02/soluciones/07_lab_build_args_labels_y_cache.answers.sh) | [cleanup](../02/cleanup/07_lab_build_args_labels_y_cache.cleanup.sh) | [🎬](../02/soluciones/07_lab_build_args_labels_y_cache.cast) |
| 08 | `08_lab_healthcheck_restart_y_diagnostico.sh` | [08_lab_healthcheck_restart_y_diagnostico.md](../02/soluciones/08_lab_healthcheck_restart_y_diagnostico.md) | [answers](../02/soluciones/08_lab_healthcheck_restart_y_diagnostico.answers.sh) | [cleanup](../02/cleanup/08_lab_healthcheck_restart_y_diagnostico.cleanup.sh) | [🎬](../02/soluciones/08_lab_healthcheck_restart_y_diagnostico.cast) |
| 09 | `09_lab_logs_rotacion_y_stats.sh` | [09_lab_logs_rotacion_y_stats.md](../02/soluciones/09_lab_logs_rotacion_y_stats.md) | [answers](../02/soluciones/09_lab_logs_rotacion_y_stats.answers.sh) | [cleanup](../02/cleanup/09_lab_logs_rotacion_y_stats.cleanup.sh) | [🎬](../02/soluciones/09_lab_logs_rotacion_y_stats.cast) |

### 3. Kubernetes — `03/scripts/`

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_lab_pods_deployments_estrategias.sh` | [01_lab_pods_deployments_estrategias.md](../03/soluciones/01_lab_pods_deployments_estrategias.md) | [answers](../03/soluciones/01_lab_pods_deployments_estrategias.answers.sh) | [cleanup](../03/cleanup/01_lab_pods_deployments_estrategias.cleanup.sh) | [🎬](../03/soluciones/01_lab_pods_deployments_estrategias.cast) |
| 02 | `02_lab_sondas_probes_y_recursos.sh` | [02_lab_sondas_probes_y_recursos.md](../03/soluciones/02_lab_sondas_probes_y_recursos.md) | [answers](../03/soluciones/02_lab_sondas_probes_y_recursos.answers.sh) | [cleanup](../03/cleanup/02_lab_sondas_probes_y_recursos.cleanup.sh) | [🎬](../03/soluciones/02_lab_sondas_probes_y_recursos.cast) |
| 03 | `03_lab_configmaps_secrets_y_volumenes.sh` | [03_lab_configmaps_secrets_y_volumenes.md](../03/soluciones/03_lab_configmaps_secrets_y_volumenes.md) | [answers](../03/soluciones/03_lab_configmaps_secrets_y_volumenes.answers.sh) | [cleanup](../03/cleanup/03_lab_configmaps_secrets_y_volumenes.cleanup.sh) | [🎬](../03/soluciones/03_lab_configmaps_secrets_y_volumenes.cast) |
| 04 | `04_lab_dryrun_y_manifiestos.sh` | [04_lab_dryrun_y_manifiestos.md](../03/soluciones/04_lab_dryrun_y_manifiestos.md) | [answers](../03/soluciones/04_lab_dryrun_y_manifiestos.answers.sh) | [cleanup](../03/cleanup/04_lab_dryrun_y_manifiestos.cleanup.sh) | [🎬](../03/soluciones/04_lab_dryrun_y_manifiestos.cast) |
| 05 | `05_lab_taints_y_tolerations.sh` | [05_lab_taints_y_tolerations.md](../03/soluciones/05_lab_taints_y_tolerations.md) | [answers](../03/soluciones/05_lab_taints_y_tolerations.answers.sh) | [cleanup](../03/cleanup/05_lab_taints_y_tolerations.cleanup.sh) | [🎬](../03/soluciones/05_lab_taints_y_tolerations.cast) |
| 06 | `06_lab_requests_limits_y_qos.sh` | [06_lab_requests_limits_y_qos.md](../03/soluciones/06_lab_requests_limits_y_qos.md) | [answers](../03/soluciones/06_lab_requests_limits_y_qos.answers.sh) | [cleanup](../03/cleanup/06_lab_requests_limits_y_qos.cleanup.sh) | [🎬](../03/soluciones/06_lab_requests_limits_y_qos.cast) |
| 07 | `07_lab_nodes_affinity_y_drain.sh` | [07_lab_nodes_affinity_y_drain.md](../03/soluciones/07_lab_nodes_affinity_y_drain.md) | [answers](../03/soluciones/07_lab_nodes_affinity_y_drain.answers.sh) | [cleanup](../03/cleanup/07_lab_nodes_affinity_y_drain.cleanup.sh) | [🎬](../03/soluciones/07_lab_nodes_affinity_y_drain.cast) |
| 08 | `08_lab_services_y_networkpolicy.sh` | [08_lab_services_y_networkpolicy.md](../03/soluciones/08_lab_services_y_networkpolicy.md) | [answers](../03/soluciones/08_lab_services_y_networkpolicy.answers.sh) | [cleanup](../03/cleanup/08_lab_services_y_networkpolicy.cleanup.sh) | [🎬](../03/soluciones/08_lab_services_y_networkpolicy.cast) |
| 09 | `09_lab_mariadb_statefulset_y_pvc.sh` | [09_lab_mariadb_statefulset_y_pvc.md](../03/soluciones/09_lab_mariadb_statefulset_y_pvc.md) | [answers](../03/soluciones/09_lab_mariadb_statefulset_y_pvc.answers.sh) | [cleanup](../03/cleanup/09_lab_mariadb_statefulset_y_pvc.cleanup.sh) | [🎬](../03/soluciones/09_lab_mariadb_statefulset_y_pvc.cast) |
| 10 | `10_lab_pods_basicos.sh` | [10_lab_pods_basicos.md](../03/soluciones/10_lab_pods_basicos.md) | [answers](../03/soluciones/10_lab_pods_basicos.answers.sh) | [cleanup](../03/cleanup/10_lab_pods_basicos.cleanup.sh) | [🎬](../03/soluciones/10_lab_pods_basicos.cast) |
| 11 | `11_lab_ciclo_de_vida_pod.sh` | [11_lab_ciclo_de_vida_pod.md](../03/soluciones/11_lab_ciclo_de_vida_pod.md) | [answers](../03/soluciones/11_lab_ciclo_de_vida_pod.answers.sh) | [cleanup](../03/cleanup/11_lab_ciclo_de_vida_pod.cleanup.sh) | [🎬](../03/soluciones/11_lab_ciclo_de_vida_pod.cast) |
| 12 | `12_lab_viaje_del_pod_events_y_logs.sh` | [12_lab_viaje_del_pod_events_y_logs.md](../03/soluciones/12_lab_viaje_del_pod_events_y_logs.md) | [answers](../03/soluciones/12_lab_viaje_del_pod_events_y_logs.answers.sh) | [cleanup](../03/cleanup/12_lab_viaje_del_pod_events_y_logs.cleanup.sh) | [🎬](../03/soluciones/12_lab_viaje_del_pod_events_y_logs.cast) |
| 13 | `13_lab_pod_vs_deployment_selfhealing.sh` | [13_lab_pod_vs_deployment_selfhealing.md](../03/soluciones/13_lab_pod_vs_deployment_selfhealing.md) | [answers](../03/soluciones/13_lab_pod_vs_deployment_selfhealing.answers.sh) | [cleanup](../03/cleanup/13_lab_pod_vs_deployment_selfhealing.cleanup.sh) | [🎬](../03/soluciones/13_lab_pod_vs_deployment_selfhealing.cast) |
| 14 | `14_lab_hpa_carga_simulada.sh` | [14_lab_hpa_carga_simulada.md](../03/soluciones/14_lab_hpa_carga_simulada.md) | [answers](../03/soluciones/14_lab_hpa_carga_simulada.answers.sh) | [cleanup](../03/cleanup/14_lab_hpa_carga_simulada.cleanup.sh) | [🎬](../03/soluciones/14_lab_hpa_carga_simulada.cast) |
| 15 | `15_lab_statefulset_identidad_y_dns.sh` | [15_lab_statefulset_identidad_y_dns.md](../03/soluciones/15_lab_statefulset_identidad_y_dns.md) | [answers](../03/soluciones/15_lab_statefulset_identidad_y_dns.answers.sh) | [cleanup](../03/cleanup/15_lab_statefulset_identidad_y_dns.cleanup.sh) | [🎬](../03/soluciones/15_lab_statefulset_identidad_y_dns.cast) |
| 16 | `16_lab_daemonset_agente_por_nodo.sh` | [16_lab_daemonset_agente_por_nodo.md](../03/soluciones/16_lab_daemonset_agente_por_nodo.md) | [answers](../03/soluciones/16_lab_daemonset_agente_por_nodo.answers.sh) | [cleanup](../03/cleanup/16_lab_daemonset_agente_por_nodo.cleanup.sh) | [🎬](../03/soluciones/16_lab_daemonset_agente_por_nodo.cast) |

### 4. Gitea Actions / CI-CD — `04/scripts/`

`00_setup_gitea_local.sh` no tiene solución ni cleanup: es un setup, no un ejercicio.

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 00 | `00_setup_gitea_local.sh` | — | — | [cleanup](../04/cleanup/00_setup_gitea_local.cleanup.sh) | — |
| 01 | `01_lab_ci_basico_workflows_y_tests.sh` | [01_lab_ci_basico_workflows_y_tests.md](../04/soluciones/01_lab_ci_basico_workflows_y_tests.md) | [answers](../04/soluciones/01_lab_ci_basico_workflows_y_tests.answers.sh) | [cleanup](../04/cleanup/01_lab_ci_basico_workflows_y_tests.cleanup.sh) | [🎬](../04/soluciones/01_lab_ci_basico_workflows_y_tests.cast) || 02 | `02_lab_docker_build_y_push_dockerhub.sh` | [02_lab_docker_build_y_push_dockerhub.md](../04/soluciones/02_lab_docker_build_y_push_dockerhub.md) | [answers](../04/soluciones/02_lab_docker_build_y_push_dockerhub.answers.sh) | [cleanup](../04/cleanup/02_lab_docker_build_y_push_dockerhub.cleanup.sh) | [🎬](../04/soluciones/02_lab_docker_build_y_push_dockerhub.cast) || 03 | `03_lab_docker_build_y_push_ghcr.sh` | [03_lab_docker_build_y_push_ghcr.md](../04/soluciones/03_lab_docker_build_y_push_ghcr.md) | [answers](../04/soluciones/03_lab_docker_build_y_push_ghcr.answers.sh) | [cleanup](../04/cleanup/03_lab_docker_build_y_push_ghcr.cleanup.sh) | [🎬](../04/soluciones/03_lab_docker_build_y_push_ghcr.cast) || 04 | `04_lab_runners_github_hosted_y_self_hosted.sh` | [04_lab_runners_github_hosted_y_self_hosted.md](../04/soluciones/04_lab_runners_github_hosted_y_self_hosted.md) | [answers](../04/soluciones/04_lab_runners_github_hosted_y_self_hosted.answers.sh) | [cleanup](../04/cleanup/04_lab_runners_github_hosted_y_self_hosted.cleanup.sh) | [🎬](../04/soluciones/04_lab_runners_github_hosted_y_self_hosted.cast) || 05 | `05_lab_gh_cli_workflows_secretos_y_variables.sh` | [05_lab_gh_cli_workflows_secretos_y_variables.md](../04/soluciones/05_lab_gh_cli_workflows_secretos_y_variables.md) | [answers](../04/soluciones/05_lab_gh_cli_workflows_secretos_y_variables.answers.sh) | [cleanup](../04/cleanup/05_lab_gh_cli_workflows_secretos_y_variables.cleanup.sh) | [🎬](../04/soluciones/05_lab_gh_cli_workflows_secretos_y_variables.cast) || 06 | `06_lab_marketplace_actions_y_supply_chain.sh` | [06_lab_marketplace_actions_y_supply_chain.md](../04/soluciones/06_lab_marketplace_actions_y_supply_chain.md) | [answers](../04/soluciones/06_lab_marketplace_actions_y_supply_chain.answers.sh) | [cleanup](../04/cleanup/06_lab_marketplace_actions_y_supply_chain.cleanup.sh) | [🎬](../04/soluciones/06_lab_marketplace_actions_y_supply_chain.cast) |
### 5. Infrastructure as Code — `05/scripts/`

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_lab_ansible_adhoc_inventario_y_playbook.sh` | [01_lab_ansible_adhoc_inventario_y_playbook.md](../05/soluciones/01_lab_ansible_adhoc_inventario_y_playbook.md) | [answers](../05/soluciones/01_lab_ansible_adhoc_inventario_y_playbook.answers.sh) | [cleanup](../05/cleanup/01_lab_ansible_adhoc_inventario_y_playbook.cleanup.sh) | [🎬](../05/soluciones/01_lab_ansible_adhoc_inventario_y_playbook.cast) || 02 | `02_lab_terraform_estado_y_provider_kubernetes.sh` | [02_lab_terraform_estado_y_provider_kubernetes.md](../05/soluciones/02_lab_terraform_estado_y_provider_kubernetes.md) | [answers](../05/soluciones/02_lab_terraform_estado_y_provider_kubernetes.answers.sh) | [cleanup](../05/cleanup/02_lab_terraform_estado_y_provider_kubernetes.cleanup.sh) | [🎬](../05/soluciones/02_lab_terraform_estado_y_provider_kubernetes.cast) || 03 | `03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh` | [03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.md](../05/soluciones/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.md) | [answers](../05/soluciones/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.answers.sh) | [cleanup](../05/cleanup/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.cleanup.sh) | [🎬](../05/soluciones/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.cast) || 04 | `04_lab_terraform_modulos_outputs_y_destruccion_segura.sh` | [04_lab_terraform_modulos_outputs_y_destruccion_segura.md](../05/soluciones/04_lab_terraform_modulos_outputs_y_destruccion_segura.md) | [answers](../05/soluciones/04_lab_terraform_modulos_outputs_y_destruccion_segura.answers.sh) | [cleanup](../05/cleanup/04_lab_terraform_modulos_outputs_y_destruccion_segura.cleanup.sh) | [🎬](../05/soluciones/04_lab_terraform_modulos_outputs_y_destruccion_segura.cast) || 05 | `05_lab_ansible_roles_plantillas_y_factos.sh` | [05_lab_ansible_roles_plantillas_y_factos.md](../05/soluciones/05_lab_ansible_roles_plantillas_y_factos.md) | [answers](../05/soluciones/05_lab_ansible_roles_plantillas_y_factos.answers.sh) | [cleanup](../05/cleanup/05_lab_ansible_roles_plantillas_y_factos.cleanup.sh) | [🎬](../05/soluciones/05_lab_ansible_roles_plantillas_y_factos.cast) || 06 | `06_lab_ansible_vault_idempotencia_y_lint.sh` | [06_lab_ansible_vault_idempotencia_y_lint.md](../05/soluciones/06_lab_ansible_vault_idempotencia_y_lint.md) | [answers](../05/soluciones/06_lab_ansible_vault_idempotencia_y_lint.answers.sh) | [cleanup](../05/cleanup/06_lab_ansible_vault_idempotencia_y_lint.cleanup.sh) | [🎬](../05/soluciones/06_lab_ansible_vault_idempotencia_y_lint.cast) || 07 | `07_lab_generar_proyecto_ansible_debian.sh` | [07_lab_generar_proyecto_ansible_debian.md](../05/soluciones/07_lab_generar_proyecto_ansible_debian.md) | [answers](../05/soluciones/07_lab_generar_proyecto_ansible_debian.answers.sh) | [cleanup](../05/cleanup/07_lab_generar_proyecto_ansible_debian.cleanup.sh) | [🎬](../05/soluciones/07_lab_generar_proyecto_ansible_debian.cast) |
### 6. Helm y GitOps — `06/scripts/`

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_lab_helm_chart_lint_template_install_rollback.sh` | [01_lab_helm_chart_lint_template_install_rollback.md](../06/soluciones/01_lab_helm_chart_lint_template_install_rollback.md) | [answers](../06/soluciones/01_lab_helm_chart_lint_template_install_rollback.answers.sh) | [cleanup](../06/cleanup/01_lab_helm_chart_lint_template_install_rollback.cleanup.sh) | [🎬](../06/soluciones/01_lab_helm_chart_lint_template_install_rollback.cast) || 02 | `02_lab_helm_dependencias_hooks_y_test.sh` | [02_lab_helm_dependencias_hooks_y_test.md](../06/soluciones/02_lab_helm_dependencias_hooks_y_test.md) | [answers](../06/soluciones/02_lab_helm_dependencias_hooks_y_test.answers.sh) | [cleanup](../06/cleanup/02_lab_helm_dependencias_hooks_y_test.cleanup.sh) | [🎬](../06/soluciones/02_lab_helm_dependencias_hooks_y_test.cast) || 03 | `03_lab_helm_values_schema_y_secretos.sh` | [03_lab_helm_values_schema_y_secretos.md](../06/soluciones/03_lab_helm_values_schema_y_secretos.md) | [answers](../06/soluciones/03_lab_helm_values_schema_y_secretos.answers.sh) | [cleanup](../06/cleanup/03_lab_helm_values_schema_y_secretos.cleanup.sh) | [🎬](../06/soluciones/03_lab_helm_values_schema_y_secretos.cast) || 04 | `04_lab_gitops_argocd_sync_drift_selfheal.sh` | [04_lab_gitops_argocd_sync_drift_selfheal.md](../06/soluciones/04_lab_gitops_argocd_sync_drift_selfheal.md) | [answers](../06/soluciones/04_lab_gitops_argocd_sync_drift_selfheal.answers.sh) | [cleanup](../06/cleanup/04_lab_gitops_argocd_sync_drift_selfheal.cleanup.sh) | [🎬](../06/soluciones/04_lab_gitops_argocd_sync_drift_selfheal.cast) || 05 | `05_lab_gitops_kustomize_applicationset_rollback.sh` | [05_lab_gitops_kustomize_applicationset_rollback.md](../06/soluciones/05_lab_gitops_kustomize_applicationset_rollback.md) | [answers](../06/soluciones/05_lab_gitops_kustomize_applicationset_rollback.answers.sh) | [cleanup](../06/cleanup/05_lab_gitops_kustomize_applicationset_rollback.cleanup.sh) | [🎬](../06/soluciones/05_lab_gitops_kustomize_applicationset_rollback.cast) |
### 7. HashiCorp Vault — `07/scripts/`

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_lab_vault_configuracion_servidor.sh` | [01_lab_vault_configuracion_servidor.md](../07/soluciones/01_lab_vault_configuracion_servidor.md) | [answers](../07/soluciones/01_lab_vault_configuracion_servidor.answers.sh) | [cleanup](../07/cleanup/01_lab_vault_configuracion_servidor.cleanup.sh) | [🎬](../07/soluciones/01_lab_vault_configuracion_servidor.cast) || 02 | `02_lab_vault_sellado_desellado_rekey.sh` | [02_lab_vault_sellado_desellado_rekey.md](../07/soluciones/02_lab_vault_sellado_desellado_rekey.md) | [answers](../07/soluciones/02_lab_vault_sellado_desellado_rekey.answers.sh) | [cleanup](../07/cleanup/02_lab_vault_sellado_desellado_rekey.cleanup.sh) | [🎬](../07/soluciones/02_lab_vault_sellado_desellado_rekey.cast) || 03 | `03_lab_external_secrets_vault.sh` | [03_lab_external_secrets_vault.md](../07/soluciones/03_lab_external_secrets_vault.md) | [answers](../07/soluciones/03_lab_external_secrets_vault.answers.sh) | [cleanup](../07/cleanup/03_lab_external_secrets_vault.cleanup.sh) | [🎬](../07/soluciones/03_lab_external_secrets_vault.cast) |
### 8. Proyecto integrador — `08/scripts/`

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 00 | `00_setup_entorno_integrador.sh` | [00_setup_entorno_integrador.md](../08/soluciones/00_setup_entorno_integrador.md) | [answers](../08/soluciones/00_setup_entorno_integrador.answers.sh) | — | — |
| 01 | `01_lab_ci_gitea_actions.sh` | [01_lab_ci_gitea_actions.md](../08/soluciones/01_lab_ci_gitea_actions.md) | [answers](../08/soluciones/01_lab_ci_gitea_actions.answers.sh) | [cleanup](../08/cleanup/01_lab_ci_gitea_actions.cleanup.sh) | [🎬](../08/soluciones/01_lab_ci_gitea_actions.cast) || 02 | `02_lab_build_push_registry.sh` | [02_lab_build_push_registry.md](../08/soluciones/02_lab_build_push_registry.md) | [answers](../08/soluciones/02_lab_build_push_registry.answers.sh) | [cleanup](../08/cleanup/02_lab_build_push_registry.cleanup.sh) | [🎬](../08/soluciones/02_lab_build_push_registry.cast) || 03 | `03_lab_despliegue_k8s.sh` | [03_lab_despliegue_k8s.md](../08/soluciones/03_lab_despliegue_k8s.md) | [answers](../08/soluciones/03_lab_despliegue_k8s.answers.sh) | [cleanup](../08/cleanup/03_lab_despliegue_k8s.cleanup.sh) | [🎬](../08/soluciones/03_lab_despliegue_k8s.cast) || 04 | `04_lab_ingress_microservicios.sh` | [04_lab_ingress_microservicios.md](../08/soluciones/04_lab_ingress_microservicios.md) | [answers](../08/soluciones/04_lab_ingress_microservicios.answers.sh) | [cleanup](../08/cleanup/04_lab_ingress_microservicios.cleanup.sh) | [🎬](../08/soluciones/04_lab_ingress_microservicios.cast) || 05 | `05_lab_helm_gitops.sh` | [05_lab_helm_gitops.md](../08/soluciones/05_lab_helm_gitops.md) | [answers](../08/soluciones/05_lab_helm_gitops.answers.sh) | [cleanup](../08/cleanup/05_lab_helm_gitops.cleanup.sh) | [🎬](../08/soluciones/05_lab_helm_gitops.cast) |
### 9. Observabilidad — `09/scripts/`

Va al final: necesita 8 GB de RAM.

| # | Script | Solución | Respuesta | Cleanup | Grabación |
|---|---|---|---|---|---|
| 01 | `01_lab_metricas_prometheus_y_caos.sh` | [01_lab_metricas_prometheus_y_caos.md](../09/soluciones/01_lab_metricas_prometheus_y_caos.md) | [answers](../09/soluciones/01_lab_metricas_prometheus_y_caos.answers.sh) | [cleanup](../09/cleanup/01_lab_metricas_prometheus_y_caos.cleanup.sh) | [🎬](../09/soluciones/01_lab_metricas_prometheus_y_caos.cast) || 02 | `02_lab_servicemonitor_y_descubrimiento.sh` | [02_lab_servicemonitor_y_descubrimiento.md](../09/soluciones/02_lab_servicemonitor_y_descubrimiento.md) | [answers](../09/soluciones/02_lab_servicemonitor_y_descubrimiento.answers.sh) | [cleanup](../09/cleanup/02_lab_servicemonitor_y_descubrimiento.cleanup.sh) | [🎬](../09/soluciones/02_lab_servicemonitor_y_descubrimiento.cast) || 03 | `03_lab_promql_recording_rules_y_slo.sh` | [03_lab_promql_recording_rules_y_slo.md](../09/soluciones/03_lab_promql_recording_rules_y_slo.md) | [answers](../09/soluciones/03_lab_promql_recording_rules_y_slo.answers.sh) | [cleanup](../09/cleanup/03_lab_promql_recording_rules_y_slo.cleanup.sh) | [🎬](../09/soluciones/03_lab_promql_recording_rules_y_slo.cast) || 04 | `04_lab_alertmanager_rutas_silencios_e_inhibicion.sh` | [04_lab_alertmanager_rutas_silencios_e_inhibicion.md](../09/soluciones/04_lab_alertmanager_rutas_silencios_e_inhibicion.md) | [answers](../09/soluciones/04_lab_alertmanager_rutas_silencios_e_inhibicion.answers.sh) | [cleanup](../09/cleanup/04_lab_alertmanager_rutas_silencios_e_inhibicion.cleanup.sh) | [🎬](../09/soluciones/04_lab_alertmanager_rutas_silencios_e_inhibicion.cast) || 05 | `05_lab_loki_logql_y_metricas_de_logs.sh` | [05_lab_loki_logql_y_metricas_de_logs.md](../09/soluciones/05_lab_loki_logql_y_metricas_de_logs.md) | [answers](../09/soluciones/05_lab_loki_logql_y_metricas_de_logs.answers.sh) | [cleanup](../09/cleanup/05_lab_loki_logql_y_metricas_de_logs.cleanup.sh) | [🎬](../09/soluciones/05_lab_loki_logql_y_metricas_de_logs.cast) || 06 | `06_lab_grafana_dashboards_como_codigo.sh` | [06_lab_grafana_dashboards_como_codigo.md](../09/soluciones/06_lab_grafana_dashboards_como_codigo.md) | [answers](../09/soluciones/06_lab_grafana_dashboards_como_codigo.answers.sh) | [cleanup](../09/cleanup/06_lab_grafana_dashboards_como_codigo.cleanup.sh) | [🎬](../09/soluciones/06_lab_grafana_dashboards_como_codigo.cast) || 07 | `07_lab_opentelemetry_trazas_y_tempo.sh` | [07_lab_opentelemetry_trazas_y_tempo.md](../09/soluciones/07_lab_opentelemetry_trazas_y_tempo.md) | [answers](../09/soluciones/07_lab_opentelemetry_trazas_y_tempo.answers.sh) | [cleanup](../09/cleanup/07_lab_opentelemetry_trazas_y_tempo.cleanup.sh) | [🎬](../09/soluciones/07_lab_opentelemetry_trazas_y_tempo.cast) |
## Limpieza

Cada ejercicio tiene su `.cleanup.sh` en `<mod>/cleanup/`.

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
for c in 01/cleanup/*.cleanup.sh; do bash "$c"; done
```

## Requisitos previos por bloque

| Bloque | Requisitos |
|---|---|
| Git (`01`) | `git` (cualquier versión moderna), `python3` para los `.answers.sh` |
| Docker (`02`) | `docker` + plugin `docker compose` v2 |
| Kubernetes (`03`) | clúster **k3d** + `kubectl` |
| CI/CD (`04`) | Gitea + `act_runner` locales (los levanta `04/scripts/00_setup_gitea_local.sh`); `docker`; `tea`/`gh` opcional |
| Infrastructure as Code (`05`) | `kubectl` + clúster k3d; Terraform se instala solo (SHA256 de HashiCorp); Ansible en el venv compartido `devops-taskflow-tools/venvs/ansible` + `community.general`; `sudo` para los labs con `apt` |
| Helm y GitOps (`06`) | clúster k3d `tf-lab` + `helm` + `kubectl`; los labs 04–05 requieren el stack de Gitea del módulo `04` (`04/scripts/00_setup_gitea_local.sh`) |
| HashiCorp Vault (`07`) | `curl` + `python3` + `sha256sum` (labs 01–02); `helm` + `kubectl` + clúster k3d `tf-lab` (lab 03) |
| Proyecto integrador (`08`) | clúster k3d `tf-lab` con Traefik, registry local `:5000` alcanzable desde los nodos (lab 00), Gitea + runner (módulo `04`), ArgoCD (módulo `06`); `docker`, `kubectl`, `helm`, `k3d`, `curl`, `python3` |
| Observabilidad (`09`) | clúster con kube-prometheus-stack, Grafana y Loki; **8 GB de RAM** |
