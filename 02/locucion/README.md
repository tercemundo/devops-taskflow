# Locución — Módulo 02 (Docker & Compose)

Videos con voz narrada de cada laboratorio del módulo, generados
automáticamente con el pipeline del framework (guion → voz IA → demo →
ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** en esta misma carpeta (`<lab>.guion.md`, prosa sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 01 | `01_lab_volumenes_y_persistencia.mp4` | Volúmenes nombrados, bind mount de init, el volumen sobrevive, backup | 1:02 |
| 02 | `02_lab_multistage_optimizacion.mp4` | Imagen pesada vs multi-stage, usuario no root, comparación de tamaños | 0:49 |
| 03 | `03_lab_redes_aisladas_compose.mp4` | Race condition al arrancar, espera por healthcheck, red internal | 1:05 |
| 04 | `04_lab_save_load_y_export_import.mp4` | save/load completo vs export/import del filesystem | 1:02 |
| 05 | `05_lab_registry_privado_push_pull.mp4` | Registro privado, push, recuperar con pull, digest | 1:00 |
| 06 | `06_lab_variables_entorno_e_env_file.mp4` | Variables con `-e`, env-file, inspect, precedencia | 0:55 |
| 07 | `07_lab_build_args_labels_y_cache.mp4` | ARG vs ENV, labels, caché de capas y cuándo se rompe | 1:00 |
| 08 | `08_lab_healthcheck_restart_y_diagnostico.mp4` | HEALTHCHECK, unhealthy, crash-loop y diagnóstico | 1:23 |
| 09 | `09_lab_logs_rotacion_y_stats.mp4` | Rotación de logs, filtros, docker stats, limpieza selectiva | 0:58 |

**Total: 9 videos, ~9 min 13 s, ~23 MB.**

## Regenerar

```bash
bash scripts/gen-clase.sh <lab>   # un lab de este módulo
```

Cada corrida rehace el escenario desde cero, verifica que la respuesta quede
en verde antes de publicar el video, y reescribe el MP4.
