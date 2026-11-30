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

### 4. Observabilidad (`scripts/04_observabilidad/`)
* `01_lab_metricas_prometheus_y_caos.sh`: Despliega un generador Python con `prometheus_client` (métricas Counter e Histogram + logs JSON), tráfico continuo, consultas PromQL/LogQL y regla de alerta en Alertmanager.

### 5. Ansible (`scripts/05_ansible/`)
* `01_lab_generar_proyecto_ansible_debian.sh`: Crea una estructura completa de Roles (`debian_hardening` y `taskflow_deploy`), plantillas Jinja2 con *Ansible Facts*, cifrado con `ansible-vault`, validación con `ansible-lint` y prueba de idempotencia (`changed=0`).
