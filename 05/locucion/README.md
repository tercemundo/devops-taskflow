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

**Total: 1 video, ~2:46, ~9 MB.**

## Regenerar

```bash
bash scripts/gen-clase.sh 08_lab_terraform_docker_ansible_ssh   # este lab
```

Cada corrida rehace el escenario desde cero, verifica que la respuesta quede
en verde antes de publicar el video, y reescribe el MP4.

Requisitos del pipeline (todos en el setup del curso): `edge-tts`, `asciinema`,
`agg` (`~/bin/agg`) y `ffmpeg`. Las colecciones Ansible `community.docker` y
`ansible.posix` tienen que estar en el venv compartido, porque este es el lab
del módulo que instala paquetes dentro de un contenedor.
