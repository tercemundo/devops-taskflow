# Solución — `04_lab_terraform_modulos_outputs_y_destruccion_segura.sh`

**Script generador:** `scripts/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.sh`  
**Escenario creado en:** `/tmp/lab-infra-tf-modulos`  
**Tema actual:** módulos reutilizables, outputs, `plan -destroy` como ensayo,
`import` y destrucción segura de lo que creó el lab.

> **Toolchain.** Terraform se instala sólo si falta (SHA256 verificado) en
> `/home/devops/devops-taskflow-tools/bin/terraform`.
>
> **Alcance.** El `apply` crea **un único namespace nuevo**:
> `taskflow-tf-mod-uno`. `monitoring` sólo se **lee** (`create = false`) y los
> namespaces `taskflow-*` y el cluster k3d no se tocan.

---

## 1. Módulos: encapsular y reutilizar

Un **módulo** es un directorio con configuración reutilizable: entrada =
`variables`, salida = `outputs`. Este lab lo usa **dos veces** para dos
propósitos distintos.

`iac/modules/namespace/main.tf` (núcleo):

```hcl
variable "name"    { type = string }
variable "labels"  { type = map(string), default = {} }
variable "create"  {
  description = "false: sólo se LEE el namespace existente, sin gestionarlo."
  type        = bool
  default     = true
}

# Recurso gestionado. Se crea sólo si create = true.
resource "kubernetes_namespace_v1" "this" {
  count = var.create ? 1 : 0
  metadata {
    name   = var.name
    labels = merge(var.labels, { "app.kubernetes.io/managed-by" = "terraform" })
  }
}

# Cuando create = false, el módulo LEE un namespace que ya existe.
data "kubernetes_namespace_v1" "existing" {
  count = var.create ? 0 : 1
  metadata { name = var.name }
}

output "name" {
  value = var.create ? kubernetes_namespace_v1.this[0].metadata[0].name
                      : data.kubernetes_namespace_v1.existing[0].metadata[0].name
}
output "created" { value = var.create }
```

La raíz lo instancia dos veces (`iac/main.tf`):

```hcl
# Instancia 1: CREA el namespace propio del lab.
module "namespace_lab" {
  source = "./modules/namespace"
  name   = var.namespace_lab      # taskflow-tf-mod-uno
  create = true
}

# Instancia 2: REUSA un namespace que ya existe. Sólo lo lee.
module "namespace_reusado" {
  source = "./modules/namespace"
  name   = var.namespace_reusado  # monitoring
  create = false
}
```

Ideas clave:

- `source = "./modules/namespace"` (relativo a la raíz; en equipo se usaría un
  módulo publicado o un repo Git).
- **`count` condicional**: `create = true` → un recurso; `create = false` → un
  data source. El mismo código cubre crear *y* reusar.
- Los outputs del módulo se leen desde la raíz como
  `module.namespace_lab.name`.

---

## 2. Outputs

`iac/outputs.tf`:

```hcl
output "namespace_creado"  { value = module.namespace_lab.name }
output "namespace_reusado" { value = module.namespace_reusado.name }
output "resumen" {
  value = {
    creado  = "${module.namespace_lab.name} (created=${module.namespace_lab.created})"
    reusado = "${module.namespace_reusado.name} (created=${module.namespace_reusado.created})"
  }
}
```

Salida real de `terraform output`:

```text
namespace_creado = "taskflow-tf-mod-uno"
namespace_reusado = "monitoring"
resumen = {
  "creado" = "taskflow-tf-mod-uno (created=true)"
  "reusado" = "monitoring (created=false)"
}
```

`terraform output -json` es consumible por scripts (así lo verifican las
respuestas). Los outputs **no contienen secretos**: muestran nombres, no
credenciales.

---

## 3. `plan -destroy` como ensayo

```bash
terraform plan -destroy
```

Calcula **qué se borraría** sin ejecutar nada:

```text
  # module.namespace_lab.kubernetes_namespace_v1.this[0] will be destroyed
Plan: 0 to add, 0 to change, 1 to destroy.
```

| Punto | Detalle |
|---|---|
| Sólo 1 destrucción | El namespace del lab; `monitoring` aparece sólo como lectura de data source |
| No toca nada | El namespace sigue `Active` después del ensayo |
| Con `-detailed-exitcode` | Devuelve `2` si habría cambios (aquí: destrucciones) |

Es el paso previo obligatorio a cualquier `destroy`: **mirar antes de borrar**.

---

## 4. `import`: recuperar un objeto real al estado

Si existe un objeto en el cluster pero no en `terraform.tfstate` (estado
perdido, objeto creado a mano), `terraform import` lo adopta **sin
modificarlo**:

```bash
terraform state rm 'module.namespace_lab.kubernetes_namespace_v1.this[0]'
# state rm sólo olvida: el namespace SIGUE en el cluster

terraform import 'module.namespace_lab.kubernetes_namespace_v1.this[0]' taskflow-tf-mod-uno
# Import successful!

terraform plan   # No changes. Your infrastructure matches the configuration.
```

Secuencia real verificada en este lab:

1. `state rm` → el recurso sale del estado; el namespace **sigue existiendo**
   (el estado no es el objeto).
2. `import` → `Import successful!` con la dirección del recurso y el ID
   (`taskflow-tf-mod-uno`).
3. `plan` posterior → `No changes`: la configuración y el objeto real
   coinciden. **Si el plan propusiera cambios tras importar, sería señal de
   drift** (alguien modificó el objeto por fuera de Terraform).

---

## 5. Validación con las respuestas

```bash
bash scripts/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.sh
bash soluciones/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.answers.sh
```

Salida final:

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, toolchain, snapshot de namespaces |
| 1 | Módulo con `create`/`count`, dos instancias, outputs, sin secretos, `fmt -check` |
| 2 | `init` con módulos descargados; `validate` sin warnings |
| 3 | `apply` real (o import si el namespace ya existía sin estado) |
| 4 | Outputs: `created=true` para el creado, `created=false` para el reusado |
| 5 | `monitoring` `Active`, **fuera del estado**, con `create = false` |
| 6 | `plan -destroy`: exit `2`, **1 to destroy**, sólo el namespace del lab, nada ejecutado |
| 7 | `state rm` + `import` + `plan` → `No changes` |
| 8 | Aislamiento: único agregado `taskflow-tf-mod-uno`, ninguno eliminado |
| 9 | Sin destrucciones en los `.tf`, kubeconfig no copiado, estado ignorado |

Es **re-ejecutable** (3 corridas + ciclo frío tras regenerar el escenario, con
import automático si el namespace quedó sin estado).

---

## 6. Limpieza (destrucción real, con confirmación)

```bash
TERRAFORM_CLEANUP_CONFIRM=taskflow-infra \
  bash cleanup/07_infraascode/04_lab_terraform_modulos_outputs_y_destruccion_segura.cleanup.sh
```

- **Sin el token** (o con uno incorrecto) se niega (exit 2) y muestra el
  objeto exacto: `namespace taskflow-tf-mod-uno` en `k3d-tf-lab`.
- Con el token: `terraform destroy` del módulo (aquí **no** hay
  `prevent_destroy`), verifica que el namespace desapareció y borra
  `/tmp/lab-infra-tf-modulos`.
- **No borra** Terraform, el plugin cache, el kubeconfig, el cluster, el stack
  de Gitea ni ningún otro namespace.
- Segunda vez (con token): idempotente — responde que no hay nada que limpiar.

**Ciclo completo probado:** cleanup con token (destruye sólo su namespace) →
cleanup idempotente → respuestas recrean el lab y pasan.

---

## 7. Qué sigue en el módulo

- `05_lab_ansible_roles_plantillas_y_factos`: roles, plantillas Jinja2 y hechos.
- `06_lab_ansible_vault_idempotencia_y_lint`: Ansible Vault, `changed=0` y lint.
