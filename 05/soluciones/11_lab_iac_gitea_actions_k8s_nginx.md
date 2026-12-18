# Lab 11 — Pipeline de IaC en Gitea Actions: Terraform + Ansible → k8s (nginx)

## Objetivo

Construir un pipeline en **Gitea Actions** que despliegue un namespace en k3d,
despliegue nginx con **Terraform** (kubernetes provider), personalice el
`index.html` con **Ansible** (via `kubectl exec`), verifique el mensaje,
y destruya todo al final (`if: always()`).

## Arquitectura

```
workflow_dispatch
       │
       ▼
┌──────────────────────────────────────────────────┐
│  Gitea Actions Runner (DinD, ubuntu-latest)      │
│                                                  │
│  1. Barrido previo por label                     │
│  2. Toolchain efímero (terraform + kubectl +     │
│     ansible-core + colecciones k8s)              │
│  3. kubeconfig (del repo, URL ajustada al        │
│     gateway del runner + insecure-skip-tls)      │
│  4. terraform init / validate / plan / apply     │
│     → namespace + deployment + service           │
│  5. propagar.sh: outputs → $GITHUB_ENV           │
│  6. ansible-playbook:                            │
│     - espera Deployment ready                    │
│     - kubectl exec escribe index.html            │
│     - verifica mensaje servido                   │
│  7. Verificación final via kubectl exec          │
│  8. terraform destroy (always)                   │
│  9. Barrido final por label                      │
│ 10. RESULTADO PIPELINE K8S NGINX COMPLETADO      │
└──────────────────────────────────────────────────┘
```

## Estructura del escenario

```
/tmp/lab-infra-tf-k8s-nginx/
├── .gitea/workflows/iac-k8s-nginx.yml   # workflow del pipeline
├── iac/
│   ├── versions.tf                      # provider kubernetes
│   ├── variables.tf                     # namespace, deployment, image, replicas...
│   ├── main.tf                          # namespace + deployment + service
│   ├── outputs.tf                       # node_port, mensaje, etc.
│   └── lab.tfvars                       # valores concretos del lab
├── ansible/
│   └── playbook.yml                     # kubectl exec + verificación
├── bin/
│   └── propagar.sh                      # outputs TF → $GITHUB_ENV
├── kubeconfig.yaml                      # kubeconfig para el runner
├── files/
├── state/
└── .taskflow-lab-owner                  # marca de propiedad
```

## Componentes clave

### Terraform (iac/)

- **Provider**: `hashicorp/kubernetes` v2.35
- **Recursos**: `kubernetes_namespace`, `kubernetes_deployment`, `kubernetes_service` (NodePort)
- **Variables**: todas declaradas con tipo, descripción y validación
- **lab.tfvars**: valores concretos (namespace `iac-nginx-lab`, imagen `nginx:alpine`,
  NodePort 30080, mensaje "hola mundo desde iac con cicd!")

### Ansible (ansible/playbook.yml)

- **Espera**: Deployment listo (ready_replicas == replicas) via `kubernetes.core.k8s_info`
- **Escribe**: `kubectl exec` para crear `index.html` con el mensaje de Terraform
- **Verifica**: `kubectl exec` para confirmar que el mensaje está servido
- **Variables**: lee `TF_VAR_*` desde el entorno (propagadas por `propagar.sh`)

### propagar.sh

- Lee outputs de Terraform (`terraform output`)
- En modo pipeline: escribe a `$GITHUB_ENV` (cada step es un shell nuevo)
- En modo local: `export` directo

### kubeconfig para el runner

El runner Gitea Actions usa `network: host` (namespace del contenedor runner,
no el host físico). El lab script:

1. Lee `~/.kube/config` del host
2. Detecta la IP del gateway de la red del runner
3. Ajusta la URL del API server (`0.0.0.0` → gateway IP)
4. Agrega `insecure-skip-tls-verify: true` (el certificado del k3d no
   incluye la IP del gateway)
5. Escribe `kubeconfig.yaml` en el escenario

## Puntos de aprendizaje

1. **Gitea Actions** es compatible con workflows de GitHub Actions
2. **Terraform kubernetes provider** gestiona recursos k8s declarativamente
3. **Ansible + k8s modules** permite automatización operacional
4. **kubectl exec** es útil para personalizar contenedores sin reconstruir imágenes
5. **`if: always()`** garantiza limpieza aunque falle un paso
6. **Barrido por label** aísla los recursos del lab de otros namespaces
7. **Toolchain efímero**: el runner no trae terraform/ansible, el pipeline los instala
8. **`$GITHUB_ENV`** propaga variables entre steps (cada step es un shell nuevo)
9. **Namespace es variable reservada** en Ansible: usar `ns_name`

## Requisitos previos

- Stack Gitea arriba (`bash 04/scripts/00_setup_gitea_local.sh`)
- Runner online
- k3d `tf-lab` corriendo
- kubectl en el host (`/home/devops/devops-taskflow-tools/bin/kubectl`)

## Ejecución

```bash
# Generar escenario
bash 05/scripts/11_lab_iac_gitea_actions_k8s_nginx.sh

# Ejecutar respuesta (crea repo, pushea, dispara pipeline)
bash 05/soluciones/11_lab_iac_gitea_actions_k8s_nginx.answers.sh

# Ver en UI
# http://localhost:3000/taskflow/iac-k8s-nginx/actions

# Cleanup
bash 05/cleanup/11_lab_iac_gitea_actions_k8s_nginx.cleanup.sh --yes
```

## Notas

- El pipeline NO toca el stack de Gitea ni otros namespaces del clúster
- El cleanup es opt-in para el repo remoto (`--yes`)
- El runner no trae terraform ni ansible: el pipeline los instala por job (~40s)
- Las colecciones `kubernetes.core` y `community.kubernetes` se instalan en el job
