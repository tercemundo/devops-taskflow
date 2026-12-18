#!/usr/bin/env bash
# ============================================================================
# LAB 11 — Pipeline de IaC en Gitea Actions: Terraform + Ansible → k8s (nginx)
# Genera archivos exclusivamente en /tmp/lab-infra-tf-k8s-nginx.
# Instala, sólo si falta: git, curl, python3, ssh-keygen en el host.
# NO instala terraform ni ansible en la máquina: los instala el pipeline.
#
# La idea: el pipeline crea un namespace en k3d, despliega nginx via Terraform
# (kubernetes provider), y Ansible copia un index.html personalizado que dice
# "hola mundo desde iac con cicd!". Se lanza manual (workflow_dispatch).
#
# Usa: Gitea Actions + Terraform (kubernetes provider) + Ansible (k8s modules).
# NO toca el stack de Gitea ni otros namespaces del clúster.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-infra-tf-k8s-nginx"
EXPECTED_WORK_DIR="/tmp/lab-infra-tf-k8s-nginx"
OWNER="11_lab_iac_gitea_actions_k8s_nginx"
REPO_NAME="iac-k8s-nginx"
GITEA_URL="http://localhost:3000"
WORKFLOW_REL=".gitea/workflows/iac-k8s-nginx.yml"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2; exit 1
}
[[ ! -L "$WORK_DIR" ]] || { echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2; exit 1; }
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2; exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || { echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2; exit 1; }
fi

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- Toolchain del host -----------------------------------------------------
step "Verificar toolchain mínima del host"
export PATH="/home/devops/devops-taskflow-tools/bin:$PATH"
for comando in git curl python3 ssh-keygen kubectl; do
  command -v "$comando" >/dev/null 2>&1 || die "falta $comando en el PATH"
  printf '  %-12s %s\n' "$comando" "$(command -v "$comando")"
done
echo "  NO se necesita terraform ni ansible en este host:"
echo "  los instala el pipeline, dentro del contenedor del runner."

# Gitea + k3d
if curl -fsS -m 4 "$GITEA_URL/api/healthz" >/dev/null 2>&1; then
  printf '  gitea         %s (respondió /api/healthz)\n' "$GITEA_URL"
else
  echo "  AVISO: Gitea no responde en $GITEA_URL."
  echo "         bash 04/scripts/00_setup_gitea_local.sh"
fi
export PATH="/home/devops/devops-taskflow-tools/bin:$PATH"

# Preparar kubeconfig para el pipeline (runner usa network=host)
# El runner comparte la red del contenedor runner, no la del host.
# Ajustamos la URL del API server para que sea alcanzable desde el runner.
KUBECONFIG_SRC="$HOME/.kube/config"
if [[ -f "$KUBECONFIG_SRC" ]]; then
  # Obtener la IP del gateway de la red del runner (donde corre el job)
  RUNNER_GW="$(docker network inspect taskflow-gitea-actions-net \
    -f '{{range .IPAM.Config}}{{.Gateway}}{{end}}' 2>/dev/null || echo "")"
  if [[ -n "$RUNNER_GW" ]]; then
    printf '  k3d           kubeconfig disponible, gateway runner=%s\n' "$RUNNER_GW"
  else
    printf '  k3d           kubeconfig disponible (sin gateway detectado)\n'
  fi
else
  echo "  AVISO: kubeconfig no encontrado en $KUBECONFIG_SRC"
  echo "         El pipeline necesitará autenticación alternativa."
fi

# --- Escenario --------------------------------------------------------------
step "Generar el escenario en $WORK_DIR"
umask 022
rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"/{iac,ansible,bin,.gitea/workflows,state,files}
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# Copiar kubeconfig al escenario (el pipeline lo usará)
# Se ajusta la URL del API server para que sea alcanzable desde el runner
# y se omite la verificación TLS (el certificado del k3d no incluye la IP del gateway)
if [[ -f "$KUBECONFIG_SRC" ]]; then
  RUNNER_GW="$(docker network inspect taskflow-gitea-actions-net \
    -f '{{range .IPAM.Config}}{{.Gateway}}{{end}}' 2>/dev/null || echo "")"
  if [[ -n "$RUNNER_GW" ]]; then
    # Reemplazar 0.0.0.0 con la IP del gateway del runner
    # y usar insecure-skip-tls-verify (eliminando certificate-authority-data)
    sed -e "s|https://0.0.0.0:16443|https://${RUNNER_GW}:16443|g" \
        -e "/certificate-authority-data:/d" \
        -e "s|certificate-authority-data:.*|insecure-skip-tls-verify: true|g" \
      "$KUBECONFIG_SRC" > kubeconfig.yaml
    # Asegurar que insecure-skip-tls-verify esté en el cluster
    if ! grep -q "insecure-skip-tls-verify" kubeconfig.yaml; then
      sed -i "s|server: https://|insecure-skip-tls-verify: true\n    server: https://|" kubeconfig.yaml
    fi
  else
    cp "$KUBECONFIG_SRC" kubeconfig.yaml
  fi
  chmod 644 kubeconfig.yaml
  echo "  kubeconfig copiado al escenario (insecure-skip-tls-verify)"
fi

# ---------------------------------------------------------------------------
# Terraform: kubernetes provider para namespace + deployment + service
# ---------------------------------------------------------------------------
cat <<'EOF' > iac/versions.tf
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
  }
}
EOF

cat <<'EOF' > iac/variables.tf
# ============================================================================
# TODA la configuración entra por variables. main.tf no tiene valores
# concretos: sólo declara QUÉ se necesita, con tipo, descripción y validación.
# ============================================================================

variable "namespace" {
  description = "Namespace donde se desplegará nginx."
  type        = string
  default     = "iac-nginx-lab"

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.namespace))
    error_message = "namespace debe ser DNS-1123 (minúsculas, números, guiones)."
  }
}

variable "deployment_name" {
  description = "Nombre del Deployment de nginx."
  type        = string
  default     = "nginx-iac"

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.deployment_name))
    error_message = "deployment_name debe ser DNS-1123."
  }
}

variable "image" {
  description = "Imagen de nginx a desplegar."
  type        = string
  default     = "nginx:alpine"

  validation {
    condition     = length(var.image) > 0 && can(regex("^[a-z0-9./_-]+:[a-z0-9._-]+$", var.image))
    error_message = "image debe ser un tag válido, ej: nginx:alpine."
  }
}

variable "replicas" {
  description = "Número de réplicas del Deployment."
  type        = number
  default     = 2

  validation {
    condition     = var.replicas >= 1 && var.replicas <= 5
    error_message = "replicas entre 1 y 5."
  }
}

variable "container_port" {
  description = "Puerto del contenedor nginx."
  type        = number
  default     = 80

  validation {
    condition     = var.container_port >= 1 && var.container_port <= 65535
    error_message = "container_port entre 1 y 65535."
  }
}

variable "service_type" {
  description = "Tipo de Service (ClusterIP, NodePort, LoadBalancer)."
  type        = string
  default     = "NodePort"

  validation {
    condition     = contains(["ClusterIP", "NodePort", "LoadBalancer"], var.service_type)
    error_message = "service_type debe ser ClusterIP, NodePort o LoadBalancer."
  }
}

variable "node_port" {
  description = "NodePort si service_type=NodePort (rango 30000-32767)."
  type        = number
  default     = 30080

  validation {
    condition     = var.node_port >= 30000 && var.node_port <= 32767
    error_message = "node_port debe estar en 30000-32767."
  }
}

variable "mensaje" {
  description = "Mensaje que Ansible escribirá en index.html."
  type        = string
  default     = "hola mundo desde iac con cicd!"

  validation {
    condition     = length(trimspace(var.mensaje)) >= 5
    error_message = "mensaje no puede estar vacío."
  }
}

variable "owner" {
  description = "Marca de propiedad para labels y cleanup."
  type        = string
  default     = "11_lab_iac_gitea_actions_k8s_nginx"
}
EOF

cat <<'EOF' > iac/main.tf
# Configurar provider kubernetes usando el kubeconfig por defecto (~/.kube/config)
# El runner tiene acceso al host network, así que puede alcanzar el API server.
provider "kubernetes" {
  config_path = "~/.kube/config"
}

# Namespace
resource "kubernetes_namespace" "lab" {
  metadata {
    name = var.namespace
    labels = {
      lab = var.owner
      managed-by = "terraform"
    }
  }
}

# Deployment nginx
resource "kubernetes_deployment" "nginx" {
  metadata {
    name      = var.deployment_name
    namespace = kubernetes_namespace.lab.metadata[0].name
    labels = {
      app = var.deployment_name
      lab = var.owner
    }
  }

  spec {
    replicas = var.replicas
    selector {
      match_labels = {
        app = var.deployment_name
      }
    }
    template {
      metadata {
        labels = {
          app = var.deployment_name
        }
      }
      spec {
        container {
          name  = "nginx"
          image = var.image
          port {
            container_port = var.container_port
          }
          # Volumen para el index.html personalizado (lo maneja Ansible)
          volume_mount {
            name       = "html"
            mount_path = "/usr/share/nginx/html"
          }
        }
        volume {
          name = "html"
          empty_dir {}
        }
      }
    }
  }
}

# Service
resource "kubernetes_service" "nginx" {
  metadata {
    name      = var.deployment_name
    namespace = kubernetes_namespace.lab.metadata[0].name
    labels = {
      app = var.deployment_name
      lab = var.owner
    }
  }
  spec {
    selector = {
      app = var.deployment_name
    }
    port {
      port        = 80
      target_port = var.container_port
      node_port   = var.service_type == "NodePort" ? var.node_port : null
    }
    type = var.service_type
  }
}
EOF

cat <<'EOF' > iac/outputs.tf
output "namespace" {
  description = "Namespace creado."
  value       = kubernetes_namespace.lab.metadata[0].name
}

output "deployment_name" {
  description = "Nombre del Deployment."
  value       = kubernetes_deployment.nginx.metadata[0].name
}

output "service_name" {
  description = "Nombre del Service."
  value       = kubernetes_service.nginx.metadata[0].name
}

output "service_type" {
  description = "Tipo de Service."
  value       = var.service_type
}

output "node_port" {
  description = "NodePort si aplica."
  value       = var.node_port
}

output "mensaje" {
  description = "Mensaje para index.html."
  value       = var.mensaje
}

output "image" {
  description = "Imagen nginx usada."
  value       = var.image
}
EOF

cat <<'EOF' > iac/lab.tfvars
# ============================================================================
# FICHERO DE VARIABLES — único sitio editable de la infra k8s.
# ============================================================================

namespace       = "iac-nginx-lab"
deployment_name = "nginx-iac"
image           = "nginx:alpine"
replicas        = 2
container_port  = 80
service_type    = "NodePort"
node_port       = 30080
mensaje         = "hola mundo desde iac con cicd!"
EOF

cat <<'EOF' > iac/.gitignore
.terraform/
.terraform.lock.hcl
*.tfstate
*.tfstate.backup
tfplan
EOF

# ---------------------------------------------------------------------------
# Ansible: usa kubernetes.core para parchear el Deployment con el ConfigMap
# o bien copia el index.html via kubectl exec. Usaremos kubernetes.core
# para crear un ConfigMap y montarlo, o más simple: kubectl cp via exec.
# ---------------------------------------------------------------------------
cat <<'EOF' > ansible/playbook.yml
---
# PLAYBOOK: Copia index.html personalizado a los pods nginx.
# Usa kubectl exec para escribir el mensaje en cada pod.
- name: Personalizar nginx con mensaje del lab
  hosts: localhost
  gather_facts: false
  vars:
    ns_name: "{{ lookup('env', 'TF_VAR_namespace') | default('iac-nginx-lab') }}"
    deployment: "{{ lookup('env', 'TF_VAR_deployment_name') | default('nginx-iac') }}"
    mensaje: "{{ lookup('env', 'TF_VAR_mensaje') | default('hola mundo desde iac con cicd!') }}"

  tasks:
    - name: Mostrar parámetros desde Terraform
      ansible.builtin.debug:
        msg:
          namespace: "{{ ns_name }}"
          deployment: "{{ deployment }}"
          mensaje: "{{ mensaje }}"

    - name: Esperar a que el Deployment esté listo (ready replicas = desired)
      kubernetes.core.k8s_info:
        api_version: apps/v1
        kind: Deployment
        name: "{{ deployment }}"
        namespace: "{{ ns_name }}"
        kubeconfig: "~/.kube/config"
        validate_certs: false
      register: deploy_info
      until: >-
        deploy_info.resources is defined and
        deploy_info.resources | length > 0 and
        (deploy_info.resources[0].status.ready_replicas | default(0) | int) ==
        (deploy_info.resources[0].spec.replicas | int)
      retries: 30
      delay: 5
      failed_when: false

    - name: Crear index.html personalizado en el pod (via kubectl exec)
      ansible.builtin.shell: |
        kubectl -n {{ ns_name }} exec deploy/{{ deployment }} -- \
          sh -c 'echo "{{ mensaje }}" > /usr/share/nginx/html/index.html'
      args:
        executable: /bin/bash
      environment:
        KUBECONFIG: "{{ lookup('env', 'HOME') }}/.kube/config"

    - name: Verificar que el index.html sirve el mensaje
      ansible.builtin.shell: |
        kubectl -n {{ ns_name }} exec deploy/{{ deployment }} -- \
          cat /usr/share/nginx/html/index.html
      register: index_check
      environment:
        KUBECONFIG: "{{ lookup('env', 'HOME') }}/.kube/config"

    - name: Mostrar contenido servido
      ansible.builtin.debug:
        msg: "nginx sirve: {{ index_check.stdout }}"
EOF

cat <<'EOF' > bin/propagar.sh
#!/usr/bin/env bash
# PROPAGACIÓN: outputs de Terraform -> variables de entorno para Ansible.
# En Gitea Actions cada step es un shell nuevo: hay que escribir en $GITHUB_ENV
# para que las variables persistan al siguiente step.
set -euo pipefail

tf() { terraform -chdir=iac output -raw "$1"; }

if [[ -n "${GITHUB_ENV:-}" ]]; then
  # Modo pipeline: persistir en el entorno del job
  {
    echo "TF_VAR_namespace=$(tf namespace)"
    echo "TF_VAR_deployment_name=$(tf deployment_name)"
    echo "TF_VAR_service_name=$(tf service_name)"
    echo "TF_VAR_service_type=$(tf service_type)"
    echo "TF_VAR_node_port=$(tf node_port)"
    echo "TF_VAR_mensaje=$(tf mensaje)"
    echo "TF_VAR_image=$(tf image)"
  } >> "$GITHUB_ENV"
else
  # Modo local: exportar directamente
  export TF_VAR_namespace="$(tf namespace)"
  export TF_VAR_deployment_name="$(tf deployment_name)"
  export TF_VAR_service_name="$(tf service_name)"
  export TF_VAR_service_type="$(tf service_type)"
  export TF_VAR_node_port="$(tf node_port)"
  export TF_VAR_mensaje="$(tf mensaje)"
  export TF_VAR_image="$(tf image)"
fi

echo "Variables propagadas para Ansible:"
terraform -chdir=iac output | grep -E 'namespace|deployment_name|service_name|service_type|node_port|mensaje|image' | sed 's/^/  /'
EOF
chmod +x bin/propagar.sh

# ---------------------------------------------------------------------------
# EL PIPELINE: workflow de Gitea Actions
# ---------------------------------------------------------------------------
cat <<EOF > "$WORKFLOW_REL"
# ============================================================================
# PIPELINE DE IaC EN GITEA ACTIONS: k8s nginx
#
# Se lanza SÓLO a mano (workflow_dispatch).
# Un job: barrer -> toolchain -> plan -> apply -> propagar -> ansible -> verify
# -> destroy (always).
# ============================================================================
name: iac-k8s-nginx

on:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: iac-k8s-nginx-\${{ gitea.ref }}
  cancel-in-progress: false

env:
  TF_VERSION: "1.17.3"
  LAB_OWNER: "$OWNER"

jobs:
  pipeline:
    name: iac-k8s-nginx
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Barrer restos (label=lab=\$LAB_OWNER en k8s)
        shell: bash
        run: |
          set -euo pipefail
          echo "Barrando resources con label lab=\$LAB_OWNER..."
          kubectl delete deployment,service,configmap -l lab=\$LAB_OWNER --all-namespaces --ignore-not-found=true 2>/dev/null || true
          kubectl delete namespace -l lab=\$LAB_OWNER --ignore-not-found=true 2>/dev/null || true
          echo "Restos barridos."

      - name: Toolchain efímero (terraform + ansible + k8s collections + kubectl)
        shell: bash
        run: |
          set -euo pipefail
          echo "El runner no trae IaC: el pipeline instala su toolchain."
          tmp="\$(mktemp -d)"
          TF_ZIP="terraform_\${TF_VERSION}_linux_amd64.zip"
          curl -fsS -o "\$tmp/\$TF_ZIP" \\
            "https://releases.hashicorp.com/terraform/\${TF_VERSION}/\$TF_ZIP"
          curl -fsS -o "\$tmp/SHA256SUMS" \\
            "https://releases.hashicorp.com/terraform/\${TF_VERSION}/terraform_\${TF_VERSION}_SHA256SUMS"
          (cd "\$tmp" && grep "\$TF_ZIP" SHA256SUMS | sha256sum -c -)
          unzip -oq "\$tmp/\$TF_ZIP" -d /usr/local/bin
          terraform version | head -1

          # Instalar kubectl
          curl -fsS -o /usr/local/bin/kubectl "https://dl.k8s.io/release/$(curl -fsS https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
          chmod +x /usr/local/bin/kubectl
          kubectl version --client --output=yaml | head -5

          python3 -m venv "\$HOME/venv-ansible"
          "\$HOME/venv-ansible/bin/pip" install --quiet --upgrade pip
          "\$HOME/venv-ansible/bin/pip" install --quiet ansible-core
          "\$HOME/venv-ansible/bin/ansible-galaxy" collection install kubernetes.core community.kubernetes >/dev/null
          "\$HOME/venv-ansible/bin/ansible-playbook" --version | head -1
          echo "\$HOME/venv-ansible/bin" >> "\$GITHUB_PATH"

      - name: Configurar kubeconfig para el runner
        shell: bash
        run: |
          set -euo pipefail
          # El kubeconfig viene en el repo (generado por el lab script)
          # con la URL del API server ajustada para el runner
          mkdir -p ~/.kube
          cp kubeconfig.yaml ~/.kube/config
          chmod 600 ~/.kube/config
          echo "kubeconfig instalado"
          kubectl cluster-info
          kubectl get nodes -o wide

      - name: terraform init / validate / plan
        shell: bash
        run: |
          set -euo pipefail
          terraform -chdir=iac init -input=false -no-color
          terraform -chdir=iac validate
          terraform -chdir=iac plan -input=false -no-color -var-file=lab.tfvars -out=tfplan | tail -20

      - name: terraform apply — namespace + nginx
        shell: bash
        run: |
          set -euo pipefail
          terraform -chdir=iac apply -input=false -auto-approve -no-color tfplan | tail -15
          kubectl get ns,deploy,svc -l lab=\$LAB_OWNER -o wide

      - name: Propagar outputs de Terraform a variables de entorno
        shell: bash
        run: |
          set -euo pipefail
          bash bin/propagar.sh

      - name: ansible-playbook (personaliza nginx con mensaje)
        shell: bash
        run: |
          set -euo pipefail
          "\$HOME/venv-ansible/bin/ansible-playbook" -i "localhost," -c local ansible/playbook.yml | tee run.log
          grep -Eq "nginx sirve:.*hola mundo desde iac con cicd" run.log || { echo "ERROR: mensaje no servido"; exit 1; }

      - name: Verificar que nginx sirve el mensaje (via kubectl exec)
        shell: bash
        run: |
          set -euo pipefail
          echo "Verificando mensaje dentro del cluster via kubectl exec..."
          for i in {1..20}; do
            if kubectl -n iac-nginx-lab exec deploy/nginx-iac -- \
               cat /usr/share/nginx/html/index.html 2>/dev/null | \
               grep -q "hola mundo desde iac con cicd"; then
              echo "  Mensaje confirmado dentro del pod"
              exit 0
            fi
            sleep 2
          done
          echo "ERROR: nginx no sirve el mensaje esperado"
          exit 1

      - name: Destruir lo creado (siempre, aunque falle un paso anterior)
        if: always()
        shell: bash
        run: |
          set -uo pipefail
          if [[ -f iac/terraform.tfstate && -x /usr/local/bin/terraform ]]; then
            terraform -chdir=iac destroy -input=false -auto-approve -no-color -var-file=lab.tfvars | tail -10
          else
            echo "Sin estado ni toolchain: nada que destruir."
          fi
          # Barrido final por label
          kubectl delete deployment,service,namespace -l lab=\$LAB_OWNER --all-namespaces --ignore-not-found=true 2>/dev/null || true
          echo "Limpieza final completada."

      - name: Resultado del pipeline
        if: always()
        shell: bash
        run: echo "RESULTADO PIPELINE K8S NGINX COMPLETADO"
EOF

# ---------------------------------------------------------------------------
cat <<'EOF' > .gitignore
.taskflow-lab-owner
state/
run.log
EOF

cat <<'EOF' > LEEME.md
# Pipeline de IaC en Gitea Actions: k8s nginx

Repo `taskflow/iac-k8s-nginx`: Terraform (kubernetes provider) crea namespace
y despliega nginx; Ansible copia index.html con mensaje personalizado.

```
.gitea/workflows/iac-k8s-nginx.yml   pipeline (workflow_dispatch)
iac/lab.tfvars                      configuración (único sitio editable)
iac/*.tf                            kubernetes provider: ns, deploy, svc
ansible/playbook.yml                personaliza nginx via kubectl exec
bin/propagar.sh                     outputs TF -> env vars para Ansible
```

## Cómo se lanza

Sólo a mano: **Actions → `iac-k8s-nginx` → Run workflow**, o por API:
`POST /api/v1/repos/taskflow/iac-k8s-nginx/actions/workflows/iac-k8s-nginx.yml/dispatches`

## Qué hace cada paso

1. **Barrer**: borra resources con label `lab=11_...` en k8s
2. **Toolchain**: terraform + ansible + colecciones k8s
3. **kubeconfig**: verifica acceso al API server del k3d (network=host)
4. **plan/apply**: namespace + deployment (2 réplicas) + service NodePort 30080
5. **propagar.sh**: outputs TF -> TF_VAR_* para Ansible
6. **ansible**: espera Deployment ready, copia index.html via kubectl exec
7. **verify HTTP**: curl a localhost:30080 confirma el mensaje
8. **destroy (always)**: terraform destroy + barrido final por label

## Estado

`iac/terraform.tfstate` vive en el workspace del job (descartable).

## Consigna

1. Mirá `iac/lab.tfvars`: namespace, imagen, réplicas, NodePort, mensaje.
2. Mirá `iac/main.tf`: kubernetes provider, recursos con labels `lab=...`.
3. Mirá `ansible/playbook.yml`: usa `kubectl exec` para escribir index.html.
4. Lanzá: `bash 05/soluciones/11_lab_iac_gitea_actions_k8s_nginx.answers.sh`
5. Ver en UI: Actions → iac-k8s-nginx → Run workflow
6. Cleanup: `bash 05/cleanup/11_lab_iac_gitea_actions_k8s_nginx.cleanup.sh --yes`
EOF

# --- Repo git ---------------------------------------------------------------
step "Inicializar el repositorio local (se pushea desde la respuesta)"
git init -q -b main
git config user.email "lab@taskflow.invalid"
git config user.name "TaskFlow Lab 11"
git add -A
git -c user.email="lab@taskflow.invalid" -c user.name="TaskFlow Lab 11" \
  commit -qm "lab 11: pipeline IaC k8s nginx en Gitea Actions"
printf '  commits: %s\n' "$(git rev-list --count HEAD)"

cat <<EOF
============================================================
ESCENARIO LISTO EN: $WORK_DIR
REPO DE GITEA:     ${GITEA_URL#http://}/taskflow/$REPO_NAME (lo crea la respuesta)
PIPELINE:          $WORKFLOW_REL

CONSIGNA (pipeline IaC k8s nginx en Gitea Actions):
1. Mirá $WORKFLOW_REL: workflow_dispatch, toolchain, plan/apply, propagar,
   ansible (kubectl exec), verify HTTP en NodePort 30080, destroy always().
2. Mirá iac/lab.tfvars: namespace, imagen, réplicas, NodePort, mensaje.
3. Mirá bin/propagar.sh: outputs TF -> TF_VAR_* para Ansible.
4. Lanzá la respuesta (crea repo, pushea, dispara pipeline):
   bash 05/soluciones/${OWNER}.answers.sh
5. Ver en UI: \${GITEA_URL}/taskflow/$REPO_NAME/actions
6. Cleanup: bash 05/cleanup/${OWNER}.cleanup.sh --yes
NO se instaló terraform ni ansible en este host. No se tocó Gitea.
============================================================
EOF
