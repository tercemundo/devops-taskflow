# Solución — `03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh`

**Script generador:** `scripts/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh`  
**Escenario creado en:** `/tmp/lab-infra-tf-namespace`  
**Tema actual:** cluster por IaC (sólo plan), namespace real con
`prevent_destroy = true` y reuso de namespaces existentes con `data` + `for_each`.

> **Toolchain.** Terraform se instala sólo si falta (SHA256 verificado contra
> `SHA256SUMS` de HashiCorp) en `/home/devops/devops-taskflow-tools/bin/terraform`.
>
> **Alcance.** El `apply` de este lab crea **un único namespace nuevo**:
> `taskflow-iac-lab`. Nunca borra ni modifica `monitoring`, los namespaces
> `taskflow-*` ni el cluster k3d `tf-lab`.

---

## 1. Cómo se habría creado el cluster por IaC (sólo plan)

`iac/cluster.tf` muestra el bloque que levantaría el cluster, con un
`local-exec` que ejecuta el comando real:

```hcl
resource "null_resource" "cluster_k3d" {
  count = var.crear_cluster ? 1 : 0

  provisioner "local-exec" {
    command = <<-EOT
      set -euo pipefail
      # Equivalente con k3d (lo que usa este laboratorio):
      k3d cluster create ${var.nombre_cluster} --agents 2 --wait
      # Equivalente con kind (binario oficial de Kubernetes):
      #   kind create cluster --name ${var.nombre_cluster} --wait 120s
    EOT
  }
}
```

Dos decisiones importantes:

- **`crear_cluster = false`** (defecto y valor del `terraform.tfvars`): el
  recurso no entra en el plan. El cluster `tf-lab` **ya existe** y no se recrea.
- Se muestra también la variante con el provider `tehcy/kind`, comentada para
  no descargar providers que este lab no usa.

Resultado del plan: `Plan: 1 to add` — **sólo el namespace**, el cluster no
aparece.

---

## 2. Namespace con `prevent_destroy = true`

`iac/namespace.tf`:

```hcl
resource "kubernetes_namespace_v1" "lab" {
  metadata {
    name = var.namespace_lab          # taskflow-iac-lab

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "taskflow.lab/owner"           = var.owner
      "taskflow.lab/protected"       = "true"
    }
    annotations = {
      "taskflow.lab/created-by" = "terraform-prevent-destroy-demo"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}
```

Reglas de `prevent_destroy`:

1. Es un **booleano literal**: no admite variables ni expresiones
   (`prevent_destroy = var.protegido` es un error de validación).
2. Si alguien intenta `terraform destroy`, Terraform **se niega** y el
   recurso queda en pie:

```text
Error: Instance cannot be destroyed

Resource kubernetes_namespace_v1.lab has lifecycle.prevent_destroy set, but
the plan calls for this resource to be destroyed.
```

3. Vive en la **configuración**, no en el estado: por eso el cleanup del lab
   (que sí debe retirarlo) desactiva la directiva en el `.tf` antes del
   destroy, con el respaldo del archivo, y recién entonces destruye.

---

## 3. Reuso de namespaces existentes

`iac/reuse.tf`:

```hcl
data "kubernetes_namespace_v1" "reutilizados" {
  for_each = toset(var.namespaces_reutilizados)   # ["monitoring", "taskflow-lab"]

  metadata {
    name = each.value
  }
}
```

Un **data source** consulta el cluster durante el plan y **no propone
cambios**: no lo crea, no lo modifica y no lo borra. Es la forma declarativa de
reusar infraestructura ajena sin apropiarse de ella.

| Elemento | Acción en el plan | Efecto en el cluster |
|---|---|---|
| `resource "kubernetes_namespace_v1" "lab"` | `create` | Se aplica: **1 namespace nuevo** |
| `data "kubernetes_namespace_v1" "reutilizados"` | lectura | **Ninguno** |
| `null_resource.cluster_k3d` (`crear_cluster=false`) | fuera del plan | **Ninguno** |

Tras el `apply`, `terraform state list` muestra:

```text
data.kubernetes_namespace_v1.reutilizados["monitoring"]
data.kubernetes_namespace_v1.reutilizados["taskflow-lab"]
kubernetes_namespace_v1.lab
```

Sólo **un** recurso gestionado (`grep -cv '^data\.'` = 1); los data sources
aparecen como lecturas, no como recursos propios.

Outputs:

```text
cluster_creado_por_iac = false
namespace_creado = "taskflow-iac-lab"
namespaces_reutilizados = {
  "monitoring" = "monitoring"
  "taskflow-lab" = "taskflow-lab"
}
```

---

## 4. Ciclo completo del lab

```bash
bash scripts/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh

cd /tmp/lab-infra-tf-namespace/iac
terraform init
terraform plan        # Plan: 1 to add (sólo el namespace; el cluster no aparece)
terraform apply       # crea taskflow-iac-lab
terraform destroy     # SE NIEGA: prevent_destroy
terraform apply       # segundo apply: No changes (idempotencia)
```

Salidas reales verificadas:

- `apply` → `Apply complete! Resources: 1 added, 0 changed, 0 destroyed.`
- `destroy` → exit distinto de 0, mensaje `has lifecycle.prevent_destroy set`,
  el namespace sigue `Active` y el estado sigue gestionándolo.
- segundo `apply` → `No changes. Your infrastructure matches the configuration.`

---

## 5. Validación con las respuestas

```bash
bash scripts/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh
bash soluciones/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.answers.sh
```

Salida final:

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, toolchain y snapshot de namespaces del cluster |
| 1 | `prevent_destroy` literal, cluster con `crear_cluster=false`, `for_each` del reuso, sin secretos, `fmt -check` |
| 2 | `init` OK con lock file de `kubernetes` + `null`; `validate` sin warnings |
| 3 | Plan: `1 to add`; **no** incluye `null_resource.cluster_k3d`; outputs con `monitoring` y `taskflow-lab` |
| 4 | `apply` real (o import si el namespace ya existía sin estado) |
| 5 | Estado con 1 recurso gestionado; namespace `Active` con sus labels |
| 6 | `destroy` **falla** por `prevent_destroy`; namespace sigue existiendo |
| 7 | Segundo `apply` → `No changes` |
| 8 | Reuso: outputs correctos; `monitoring` y `taskflow-lab` intactos y fuera del estado |
| 9 | Aislamiento: el único namespace agregado es `taskflow-iac-lab`, ninguno eliminado |
| 10 | Sin destrucciones en los `.tf`, kubeconfig no copiado, estado ignorado por git |

La respuesta es re-ejecutable: si el namespace ya existe y su estado se perdió,
lo **importa** antes del apply.

---

## 6. Limpieza (destrucción real, con confirmación)

```bash
TERRAFORM_CLEANUP_CONFIRM=taskflow-infra \
  bash cleanup/07_infraascode/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.cleanup.sh
```

- **Sin el token** el cleanup se niega (exit 2) y muestra el objeto exacto:
  `namespace taskflow-iac-lab` en el cluster `k3d-tf-lab`.
- Con el token: desactiva `prevent_destroy` en el `.tf` (respaldándolo),
  ejecuta `terraform destroy`, verifica que el namespace desapareció y borra
  `/tmp/lab-infra-tf-namespace`.
- **No borra** Terraform, el plugin cache, el kubeconfig, el cluster, el stack
  de Gitea ni ningún otro namespace.
- Segunda vez (con token): responde que no hay nada que limpiar
  (idempotente).

**Ciclo completo probado:** cleanup con token (destruye sólo su namespace) →
cleanup idempotente → respuestas recrean el lab y pasan.

---

## 7. Qué sigue en el módulo

- `04_lab_terraform_modulos_outputs_y_destruccion_segura`: módulos, outputs y
  destrucción controlada.
- `05_lab_ansible_roles_plantillas_y_factos`: roles, plantillas Jinja2 y hechos.
- `06_lab_ansible_vault_idempotencia_y_lint`: Ansible Vault, `changed=0` y lint.
