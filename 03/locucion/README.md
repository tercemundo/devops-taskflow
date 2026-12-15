# Locución — Módulo 03 (Kubernetes)

Videos con voz narrada de cada laboratorio del módulo, generados
automáticamente con el pipeline del framework (guion → voz IA → demo →
ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** en esta misma carpeta (`<lab>.guion.md`, prosa sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 01 | `01_lab_pods_deployments_estrategias.mp4` | Pods, Deployments, Rolling Update, rollback, Canary | 1:03 |
| 02 | `02_lab_sondas_probes_y_recursos.mp4` | startupProbe, readinessProbe, livenessProbe, recursos | 3:15 |
| 03 | `03_lab_configmaps_secrets_y_volumenes.mp4` | Secrets imperativos, ConfigMap, variables, montaje, recarga en caliente | 2:52 |
| 04 | `04_lab_dryrun_y_manifiestos.mp4` | dry-run client/server, apply dry-run, kubectl diff | 1:08 |
| 05 | `05_lab_taints_y_tolerations.mp4` | taint NoSchedule, toleraciones, reaplanificación | 1:10 |
| 06 | `06_lab_requests_limits_y_qos.mp4` | requests, limits, clases QoS, OOMKilled | 1:47 |
| 07 | `07_lab_nodes_affinity_y_drain.mp4` | nodeSelector, topologySpreadConstraints, cordon/drain | 1:06 |
| 08 | `08_lab_services_y_networkpolicy.mp4` | Service ClusterIP, default-deny, excepción por labels | 1:55 |
| 09 | `09_lab_mariadb_statefulset_y_pvc.mp4` | StatefulSet, Service headless, PVC, persistencia | 1:47 |
| 10 | `10_lab_pods_basicos.mp4` | Namespace, Pod suelto, inspección, mortalidad | 1:35 |
| 11 | `11_lab_ciclo_de_vida_pod.mp4` | Fases, restartPolicy, logs --previous | 1:04 |
| 12 | `12_lab_viaje_del_pod_events_y_logs.mp4` | Scheduled→Started, troubleshooting ErrImagePull, set image | 1:04 |
| 13 | `13_lab_pod_vs_deployment_selfhealing.mp4` | Deploy→RS→Pod, auto-reparación, escalado | 1:02 |
| 14 | `14_lab_hpa_carga_simulada.mp4` | HPA autoscaling/v2, métricas, escalado real con carga | 2:57 |
| 15 | `15_lab_statefulset_identidad_y_dns.mp4` | Identidad estable, DNS por réplica, PVC por réplica, orden inverso | 2:13 |
| 16 | `16_lab_daemonset_agente_por_nodo.mp4` | DaemonSet, hostPath, downward API, toleraciones, evidencia | 1:25 |

**Total: 16 videos, ~27 min 21 s, ~80 MB.**

## Regenerar

```bash
bash scripts/gen-clase.sh <lab>   # un lab de este módulo
```

Cada corrida rehace el escenario desde cero, verifica que la respuesta quede
en verde antes de publicar el video, y reescribe el MP4.
