# Solución — `10_lab_iac_gitea_actions_pipeline.sh`

**Script generador:** `05/scripts/10_lab_iac_gitea_actions_pipeline.sh`
**Escenario creado en:** `/tmp/lab-infra-tf-gitea-actions`
**Repo Gitea:** `taskflow/iac-pipeline` (se crea/pushea desde la respuesta)
**Tema:** el mismo ejercicio de los labs 08 y 09 (Terraform → Docker → Ansible → SSH) ejecutándose como **pipeline de Gitea Actions** lanzado manualmente (`workflow_dispatch`).

> **Toolchain.** El runner **no trae** Terraform ni Ansible: el pipeline los instala en cada corrida (efímero). El host solo necesita `git`, `curl`, `python3`, `ssh-keygen`.
>
> **Alcance.** El `apply` crea **un único contenedor**: `tf-lab-pipeline` (imagen `python:3.12-slim`), publicado sólo en `127.0.0.1:2242`. No toca el cluster k3d, el stack de Gitea ni ningún otro contenedor.
>
> **Secretos.** El pipeline genera su **propia** clave ed25519 en el job (`keys/`, permiso `600`) y nunca toca `~/.ssh`. No hay credenciales en el repo ni en el workflow.

---

## 1. El escenario: repositorio + workflow

```bash
bash 05/scripts/10_lab_iac_gitea_actions_pipeline.sh
cd /tmp/lab-infra-tf-gitea-actions
find . -type f | sort
```

Estructura generada:
```
/tmp/lab-infra-tf-gitea-actions/
├── .gitea/workflows/iac-pipeline.yml   ← el pipeline (solo workflow_dispatch)
├── iac/
│   ├── versions.tf
│   ├── variables.tf        (9 variables con validation)
│   ├── main.tf             (sin valores hardcodeados)
│   ├── outputs.tf          (6 outputs)
│   ├── lab.tfvars          (único sitio editable)
│   └── .gitignore
├── ansible/
│   └── playbook.yml        (código de Ansible, versionado)
├── bin/
│   └── propagar.sh         (outputs TF → inventory.yml)
├── keys/                   (clave SSH efímera, no versionada)
├── state/                  (logs)
└── LEEME.md
```

El script **no pushea** a Gitea: eso lo hace la respuesta (paso 1).

---

## 2. El workflow: un único job, pasos de pipeline clásico

```yaml
# .gitea/workflows/iac-pipeline.yml
name: iac-pipeline

on:
  workflow_dispatch:           # ← SOLO manual, nada en push/PR

jobs:
  pipeline:
    runs-on: ubuntu-latest
    steps:
      - uses: builtin:checkout

      - name: Barrer restos (label=lab=...)
        # El DinD del runner persiste; el job no. Borramos lo nuestro.

      - name: Toolchain efímero
        # Baja Terraform (SHA256 verificado) + venv Ansible + colecciones

      - name: Clave SSH efímera
        # ssh-keygen -t ed25519 en keys/ (no versionada)

      - name: terraform init / validate / plan
        # -var-file=lab.tfvars

      - name: terraform apply
        # El contenedor nace SIN ssh (se verifica)

      - name: Propagar outputs → inventory.yml
        # bash bin/propagar.sh

      - name: ansible-playbook (1a: instala sshd)
        # changed >= 1

      - name: ansible-playbook (2a: idempotencia)
        # changed = 0

      - name: Entrar por SSH y escribir mensaje
        # fingerprint, ssh con clave del job, tee /tmp/mensaje

      - name: Destruir (if: always())
        # terraform destroy -var-file=lab.tfvars
        # Verifica 0 contenedores con label=lab=...
```

---

## 3. El fichero de variables: único sitio editable

`iac/lab.tfvars` (igual que lab 09, con el puerto 2242):

```hcl
container_name = "tf-lab-pipeline"
image          = "python:3.12-slim"
ssh_host_port  = 2242
bind_ip        = "127.0.0.1"
keep_alive_command = ["sleep", "infinity"]
ssh_user    = "devops"
ssh_mensaje = "entramos desde docker"
labels = { curso = "devops-taskflow", modulo = "05" }
```

`iac/variables.tf` declara 9 variables con `type`, `description` y 6 bloques `validation`:
- nombre estilo Docker
- tag de imagen válido
- puerto 1024-65535 (prohíbe privilegiados)
- IP distinta de `0.0.0.0`
- usuario Linux válido
- mensaje no vacío

El label `lab` se inyecta via `merge()` en `main.tf` para que el barrido y el cleanup lo encuentren siempre.

---

## 4. Propagación: Terraform outputs → Ansible inventory

`bin/propagar.sh` es el puente:

```bash
tf() { terraform -chdir=iac output -raw "$1"; }
cat > ansible/inventory.yml <<YML
all:
  hosts:
    contenedor:
      ansible_connection: community.docker.docker
      ansible_host: $(tf container_name)
      ansible_user: root
      ssh_user: $(tf ssh_user)
      ssh_mensaje: "$(tf ssh_mensaje)"
      ssh_puerto: $(tf ssh_port)
      ssh_bind: $(tf bind_ip)
YML
```

> En inventario YAML las host vars van como **claves directas** hermanas de `ansible_host`. Un bloque `vars:` anidado se leería como variable literal `"vars"`.

El playbook (`ansible/playbook.yml`) usa `{{ ssh_user }}`, `{{ ssh_mensaje }}` y `{{ lookup('file', pubkey_path) }}` con `pubkey_path: ../keys/id_ed25519.pub` (relativo al playbook en `ansible/`).

---

## 5. Ejecutar la respuesta (crea repo, pushea, dispara pipeline)

```bash
bash 05/soluciones/10_lab_iac_gitea_actions_pipeline.answers.sh
```

La respuesta:
1. Verifica toolchain host + Gitea up
2. Crea/verifica repo `taskflow/iac-pipeline` en Gitea (`description=lab=...`)
3. Pushea el escenario al repo remoto
4. Valida estáticamente el workflow (tiene `workflow_dispatch`, NO `push`/`pull_request`, toolchain, plan, apply, propagar, ansible×2, SSH, destroy `always()`)
5. Dispara `POST /actions/workflows/iac-pipeline.yml/dispatches`
6. Espera a `completed success` (≈ 2-3 min)
7. Verifica logs: init/plan/apply, contenedor sin ssh, inventory generado, ansible changed=5 → changed=0, SSH escribe mensaje, destroy final, 0 contenedores
8. Cleanup con `--yes`: borra escenario local + repo remoto (HTTP 204)

Termina con:

```
RESULTADO: TODAS LAS VERIFICACIONES PASARON
```

---

## 6. Ver en la UI de Gitea

```
http://localhost:3000/taskflow/iac-pipeline/actions
→ Actions → iac-pipeline → Run workflow
```

Cada corrida:
- Se ve el job `iac-pipeline` con todos los pasos
- Los logs muestran la instalación de toolchain, el plan/apply, las dos pasadas de Ansible, el SSH, y el destroy
- Al final: `RESULTADO: PIPELINE DE IAC COMPLETADO`

---

## 7. Limpieza

```bash
# Solo local (por defecto):
bash 05/cleanup/10_lab_iac_gitea_actions_pipeline.cleanup.sh

# Local + repo remoto:
bash 05/cleanup/10_lab_iac_gitea_actions_pipeline.cleanup.sh --yes
```

Muestra el objeto exacto (directorio local + opcional repo remoto), pide confirmación (`si` o `--yes`), borra el escenario y opcionalmente el repo via `DELETE /api/v1/repos/taskflow/iac-pipeline`.

NO borra: Terraform, venv Ansible, colecciones, imagen `python:3.12-slim`, cluster k3d, stack Gitea.

---

## 8. Qué sigue en el módulo

Este lab cierra el bloque de Terraform + Ansible en el módulo 05:
- **Lab 08**: integración fija (todo hardcodeado en el script)
- **Lab 09**: parametrizado con `lab.tfvars` + propagación a Ansible
- **Lab 10**: **mismo ejercicio como pipeline en Gitea Actions** (este)

El módulo 06 (Helm + GitOps) continúa con pipelines en otro ecosistema:
`values.yaml`, `--set`, `values.schema.json`, ArgoCD sync/drift/self-heal.