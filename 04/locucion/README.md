# Locución — Módulo 04 (Gitea Actions / CI-CD)

Videos con voz narrada de cada laboratorio del módulo, generados
automáticamente con el pipeline del framework (guion → voz IA → demo →
ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** en esta misma carpeta (`<lab>.guion.md`, prosa sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 01 | `01_lab_ci_basico_workflows_y_tests.mp4` | Workflows Gitea, jobs, steps, triggers, tests Python | ~2:30 |
| 02 | `02_lab_docker_build_y_push_dockerhub.mp4` | Docker CLI, build, tag, push a Gitea Container Registry | ~3:15 |
| 03 | `03_lab_docker_build_y_push_ghcr.mp4` | Build, push y pull contra registry:2 local; comparación | ~2:45 |
| 04 | `04_lab_runners_github_hosted_y_self_hosted.mp4` | act_runner, labels, Docker-in-Docker, ejecución host | ~3:20 |
| 05 | `05_lab_gh_cli_workflows_secretos_y_variables.mp4` | API Gitea, Tea CLI, repos, runs, secretos y variables | ~2:10 |
| 06 | `06_lab_marketplace_actions_y_supply_chain.mp4` | Compatibilidad Gitea/GitHub, acciones locales, supply chain | ~2:55 |
| 07 | `07_lab_python_fastapi_pip_trivy.mp4` | Python FastAPI, pip, pytest, Swagger, Trivy, registry local | ~4:20 |
| 08 | `08_lab_nodejs_express_npm.mp4` | Node.js Express, npm, package-lock.json, Jest, registry local | ~3:30 |
| 09 | `09_lab_java_maven.mp4` | Java Maven, pom.xml, Spring Boot, JUnit 5, MockMvc, registry local | ~5:10 |

**Total: 9 videos, ~31 min, ~120 MB.**

## Regenerar

```bash
bash scripts/gen-clase.sh <lab>   # un lab de este módulo
```

Cada corrida rehace el escenario desde cero, verifica que la respuesta quede
en verde antes de publicar el video, y reescribe el MP4.
