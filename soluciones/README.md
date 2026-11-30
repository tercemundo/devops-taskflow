# Soluciones de los laboratorios (`devops-taskflow`)

Un archivo `.md` por cada script generador de la carpeta `scripts/`.
Cada solución incluye: objetivo, comandos exactos, salida esperada, verificación,
tabla de errores comunes y limpieza.

> **Cómo usarlo:** primero corrés el script generador (crea el escenario en `/tmp/lab-*`),
> después abrís el `.md` correspondiente y seguís los pasos.
>
> ```bash
> bash scripts/01_git/01_setup_conflictos_rebase.sh
> ```

## Índice

### 1. Git Mastery — `scripts/01_git/`
| Script | Solución |
|---|---|
| `01_setup_conflictos_rebase.sh` | [soluciones/01_git/01_setup_conflictos_rebase.md](01_git/01_setup_conflictos_rebase.md) |
| `02_rescate_reflog_y_hooks.sh` | [soluciones/01_git/02_rescate_reflog_y_hooks.md](01_git/02_rescate_reflog_y_hooks.md) |

### 2. Docker & Compose — `scripts/02_docker/`
| Script | Solución |
|---|---|
| `01_lab_volumenes_y_persistencia.sh` | [soluciones/02_docker/01_lab_volumenes_y_persistencia.md](02_docker/01_lab_volumenes_y_persistencia.md) |
| `02_lab_multistage_optimizacion.sh` | [soluciones/02_docker/02_lab_multistage_optimizacion.md](02_docker/02_lab_multistage_optimizacion.md) |
| `03_lab_redes_aisladas_compose.sh` | [soluciones/02_docker/03_lab_redes_aisladas_compose.md](02_docker/03_lab_redes_aisladas_compose.md) |

### 3. Kubernetes — `scripts/03_kubernetes/`
| Script | Solución |
|---|---|
| `01_lab_pods_deployments_estrategias.sh` | [soluciones/03_kubernetes/01_lab_pods_deployments_estrategias.md](03_kubernetes/01_lab_pods_deployments_estrategias.md) |
| `02_lab_sondas_probes_y_recursos.sh` | [soluciones/03_kubernetes/02_lab_sondas_probes_y_recursos.md](03_kubernetes/02_lab_sondas_probes_y_recursos.md) |
| `03_lab_configmaps_secrets_y_volumenes.sh` | [soluciones/03_kubernetes/03_lab_configmaps_secrets_y_volumenes.md](03_kubernetes/03_lab_configmaps_secrets_y_volumenes.md) |

### 4. Observabilidad — `scripts/04_observabilidad/`
| Script | Solución |
|---|---|
| `01_lab_metricas_prometheus_y_caos.sh` | [soluciones/04_observabilidad/01_lab_metricas_prometheus_y_caos.md](04_observabilidad/01_lab_metricas_prometheus_y_caos.md) |

### 5. Ansible — `scripts/05_ansible/`
| Script | Solución |
|---|---|
| `01_lab_generar_proyecto_ansible_debian.sh` | [soluciones/05_ansible/01_lab_generar_proyecto_ansible_debian.md](05_ansible/01_lab_generar_proyecto_ansible_debian.md) |

---

**Nota:** `scripts/setup-debian.sh` **no** es un ejercicio, es el setup base del curso,
por lo que no tiene solución asociada.

## Requisitos previos por bloque

| Bloque | Requisitos |
|---|---|
| Git | `git` (cualquier versión moderna) |
| Docker | `docker` + plugin `docker compose` v2 |
| Kubernetes | cluster + `kubectl` (los labs 01 y 03 de sondas/configmap no requieren addons) |
| Observabilidad | clúster con **kube-prometheus-stack** (CRDs + namespace `monitoring`) |
| Ansible | `ansible-core`, `ansible-lint`, colección `community.general` |
