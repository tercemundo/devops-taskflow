# Locución — Módulo 06 (Helm + GitOps)

Video con voz narrada del laboratorio del módulo, generado con el pipeline
del framework (guion → voz IA → demo → ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** en esta misma carpeta (`<lab>.guion.md`, prosa sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 00 | `00_helm_intro_y_repo.mp4` | Helm: qué es, parametrización básica, precedencia de values, repo OCI en Gitea | ~2:41 |
| 01 | `01_lab_helm_chart_lint_template_install_rollback.mp4` | Chart propio, lint, template, install, upgrade, rollback | ~2:07 |
| 02 | `02_lab_helm_dependencias_hooks_y_test.mp4` | Subcharts, propagación de values, hooks, helm test | ~2:03 |
| 03 | `03_lab_helm_values_schema_y_secretos.mp4` | values.schema.json, precedencia 4 niveles, secretos fuera del chart | ~1:50 |
| 04 | `04_lab_gitops_argocd_sync_drift_selfheal.mp4` | ArgoCD, Application, automated sync, drift → self-heal, prune | ~1:47 |
| 05 | `05_lab_gitops_kustomize_applicationset_rollback.mp4` | Kustomize base+overlays, ApplicationSet, rollback por git revert | ~1:52 |

**Total: 6 videos, ~12:20, ~38 MB.**

---

## Generación (sólo referencia)

```bash
bash scripts/gen-clase.sh 00_helm_intro_y_repo                    # lab 00
bash scripts/gen-clase.sh 01_lab_helm_chart_lint_template_install_rollback  # lab 01
bash scripts/gen-clase.sh 02_lab_helm_dependencias_hooks_y_test   # lab 02
bash scripts/gen-clase.sh 03_lab_helm_values_schema_y_secretos    # lab 03
bash scripts/gen-clase.sh 04_lab_gitops_argocd_sync_drift_selfheal # lab 04
bash scripts/gen-clase.sh 05_lab_gitops_kustomize_applicationset_rollback # lab 05
```