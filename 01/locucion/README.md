# Locución — Módulo 01 (Git y Gitea Local desde Cero)

Videos con voz narrada de cada laboratorio del módulo, generados
automáticamente con el pipeline del framework (guion → voz IA → demo →
ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** `01/soluciones/<lab>.guion.md` (prosa, sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 01 | `01_fundamentos_git_y_configuracion.mp4` | Qué es Git, identidad, alcances, alias, primer commit | 1:04 |
| 02 | `02_ciclo_local_staging_diff_gitignore.mp4` | Las tres áreas de trabajo, staging selectivo, commits atómicos, gitignore | 1:01 |
| 03 | `03_historial_amend_reset_revert_reflog_tag.mp4` | amend, restore, los tres reset, revert, reflog, tag anotado | 1:01 |
| 04 | `04_ramas_merge_conflictos_stash_rebase.mp4` | Ramas, fast-forward vs three-way, conflicto real, stash, rebase, cherry-pick | 1:00 |
| 05 | `05_gitea_local_despliegue_y_remote.mp4` | Gitea local: token, clave SSH, remote, push/fetch/pull, tags, prune | 1:09 |
| 06 | `06_integracion_pr_proteccion_y_actions.mp4` | Protección de main, Pull Request, Gitea Actions en verde | 1:01 |
| 07 | `07_setup_conflictos_rebase.mp4` | Conflicto real en rebase + rebase interactivo para limpiar la historia | 0:56 |
| 08 | `08_rescate_reflog_y_hooks.mp4` | Rescate con reflog tras un reset --hard + hook pre-commit contra secretos | 0:57 |
| 09 | `09_stash_worktree_flujo_paralelo.mp4` | stash sin perder trabajo + worktree para flujo paralelo | 0:59 |
| 10 | `10_cherry_pick_revert_integracion.mp4` | Cherry-pick selectivo y revert de un cambio ya publicado | 0:59 |
| 11 | `11_bisect_regresion_y_versionado.mp4` | git bisect run para localizar la regresión + versionado semver | 0:56 |
| 12 | `12_remoto_rebase_y_force_with_lease.mp4` | Historia compartida, push rechazado, pull --rebase y force-with-lease | 0:58 |

**Total: 12 videos, ~12 minutos, ~33 MB.**

## Regenerar

```bash
bash /tmp/opencode/locucion/gen-clase.sh <lab>   # un lab
for lab in 01_… 02_…; do bash …/gen-clase.sh "$lab"; done   # la serie
```

Cada corrida rehace el escenario desde cero, verifica que la respuesta quede
en verde antes de publicar el video, y reescribe el MP4.
