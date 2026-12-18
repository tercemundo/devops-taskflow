# Locución — Módulo 05 (Terraform + Ansible)

Video con voz narrada del laboratorio del módulo, generado con el pipeline
del framework (guion → voz IA → demo → ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** en esta misma carpeta (`<lab>.guion.md`, prosa sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 08 | `08_lab_terraform_docker_ansible_ssh.mp4` | Terraform crea el contenedor sin SSH, Ansible lo instala por el docker engine y se entra por SSH a escribir `entramos desde docker` | ~2:46 |
| 09 | `09_lab_terraform_variables_y_propagacion_a_ansible.mp4` | Todo configurable en `iac/lab.tfvars` con `validation`, outputs de Terraform propagados al inventario y al playbook de Ansible, y verificación cruzada tfvars ↔ outputs ↔ archivos ↔ contenedor | ~3:20 |
| 10 | `10_lab_iac_gitea_actions_pipeline.mp4` | Mismo ejercicio como pipeline en Gitea Actions: workflow_dispatch, toolchain efímero, plan/apply, propagación, ansible×2, SSH, destroy always; repo remoto creado y borrado opt-in | ~3:00 |
| 11 | `11_lab_iac_gitea_actions_k8s_nginx.mp4` | Pipeline en Gitea Actions con Terraform kubernetes provider (namespace + nginx + NodePort) y Ansible (kubectl exec escribe index.html "hola mundo desde iac con cicd!"); verify en pod, destroy always | ~3:30 |

**Total: 4 videos, ~12:36, ~35 MB.**

## Regenerar

```bash
bash scripts/gen-clase.sh 08_lab_terraform_docker_ansible_ssh            # lab 08
bash scripts/gen-clase.sh 09_lab_terraform_variables_y_propagacion_a_ansible   # lab 09
bash scripts/gen-clase.sh 10_lab_iac_gitea_actions_pipeline              # lab 10
bash scripts/gen-clase.sh 11_lab_iac_gitea_actions_k8s_nginx            # lab 11
```

Cada corrida rehace el escenario desde cero, verifica que la respuesta quede
en verde antes de publicar el video, y reescribe el MP4.

Requisitos del pipeline (todos en el setup del curso): `edge-tts`, `asciinema`,
`agg` (`~/bin/agg`) y `ffmpeg`. Las colecciones Ansible `community.docker` y
`ansible.posix` tienen que estar en el venv compartido, porque este es el lab
del módulo que instala paquetes dentro de un contenedor.
