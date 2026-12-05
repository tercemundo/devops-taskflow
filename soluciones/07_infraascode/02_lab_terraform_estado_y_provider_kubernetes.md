# Solución — `02_lab_terraform_estado_y_provider_kubernetes.sh`

**Script generador:** `scripts/07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.sh`  
**Escenario creado en:** `/tmp/lab-infra-tf-estado`  
**Tema actual:** estado de Terraform, provider de Kubernetes, ciclo
`init` → `validate` → `plan` y lectura de recursos existentes **sin aplicar nada**.

> **Toolchain.** El generador instala `terraform` en
> `/home/devops/devops-taskflow-tools/bin/terraform` **sólo si falta**, descargándolo
> de `releases.hashicorp.com` y verificando el **SHA256 contra `SHA256SUMS`** de
> HashiCorp. Versión usada: `1.17.3` (se puede fijar con `TF_VERSION`).
>
> **Alcance.** Este lab **nunca ejecuta `apply`**. No crea, modifica ni borra
> namespaces: lo comprueba el listado de namespaces del cluster antes y después
> del plan. No se toca el monitoring ni los namespaces `taskflow-*`.

---

## 1. El estado: el mapa de lo desplegado

`terraform.tfstate` es el registro de qué recursos reales corresponde a cada
bloque de configuración. Ideas clave:

- **Se genera al aplicar**, no al planificar: por eso este lab no tiene estado.
- **Es frágil y sensible**: no se edita a mano, no se sube al repositorio y no se
  borra sin entender el impacto (borrarlo *no* borra lo desplegado: deja recursos
  huérfanos que Terraform ya no conoce).
- El directorio `.terraform/` contiene los providers descargados y
  `.terraform.lock.hcl` fija sus versiones y hashes: **ese sí se versiona**.

`.gitignore` del escenario:

```text
.terraform/
.terraform.lock.hcl
*.tfstate
*.tfstate.backup
tfplan
```

> En un equipo se usaría un *backend remoto* (S3, Gitea, Terraform Cloud) para
> compartir el estado. Este lab usa el estado local porque es un ejercicio de una
> sola máquina.

---

## 2. Configuración del provider

`iac/versions.tf`:

```hcl
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}
```

`iac/main.tf`:

```hcl
provider "kubernetes" {
  config_path = var.kubeconfig
}
```

- `config_path` apunta a `/home/devops/devops-taskflow-tools/kubeconfig`: **no hay
  tokens, usuarios ni contraseñas en los `.tf`**.
- En el provider **3.x** el tipo vigente es `kubernetes_namespace_v1`; el nombre
  `kubernetes_namespace` sigue existiendo pero emite
  `Warning: Deprecated Resource → use kubernetes_namespace_v1`.
- `terraform fmt -check -recursive` pasa sin diferencias: formato canónico de HCL.

---

## 3. Data source: reuso sin escritura

```hcl
data "kubernetes_namespace_v1" "existente" {
  metadata {
    name = var.namespace_existente   # "monitoring"
  }
}
```

Un **data source** consulta el cluster durante el plan y **no propone cambios**:
no lo crea, no lo modifica y no lo borra. Es la forma declarativa de *reusar* algo
que ya existe sin duplicarlo ni apropiarse de él.

| Elemento | Acción en el plan | Efecto en el cluster |
|---|---|---|
| `resource "kubernetes_namespace_v1" "pendiente"` | `create` | **Ninguno**: no se aplica |
| `data "kubernetes_namespace_v1" "existente"` | lectura | **Ninguno** |

---

## 4. El ciclo `init` → `validate` → `plan`

```bash
cd /tmp/lab-infra-tf-estado/iac
terraform init        # descarga providers y crea el lock file
terraform validate    # valida sintaxis y tipos
terraform plan        # calcula los cambios
```

Salidas reales:

```text
Terraform has been successfully initialized!
Success! The configuration is valid.
Plan: 1 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + namespace_leido_sin_cambios = "monitoring"
  + namespace_que_se_planifica  = "taskflow-tf-estado"
```

`plan -detailed-exitcode` devuelve:

| Código | Significado |
|---|---|
| `0` | Sin cambios |
| `1` | Error |
| `2` | Hay cambios pendientes ← **lo que devuelve este lab** |

Con `-out=tfplan` se guarda un plan binario reproducible que se aplica después
con `terraform apply "tfplan"`. En este lab **no se aplica**.

`terraform plan -json` (vía `terraform show -json tfplan`) permite verificar por
programa que sólo hay una creación:

```text
resource_changes: {'kubernetes_namespace_v1.pendiente': ['create']}
outputs planificados: {'namespace_leido_sin_cambios': 'monitoring',
                       'namespace_que_se_planifica': 'taskflow-tf-estado'}
OK: sólo una creación planificada, sin delete ni update
```

---

## 5. Validación con las respuestas

```bash
bash scripts/07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.sh
REQUIRE_TERRAFORM=1 \
  bash soluciones/07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.answers.sh
```

Salida final:

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, toolchain y cluster accesible (21 namespaces) |
| 1 | Provider `~> 3.0`, `config_path`, recurso + data source, sin secretos, `fmt -check` |
| 2 | `init` OK, `.terraform.lock.hcl` con hash de `hashicorp/kubernetes` |
| 3 | `validate` sin errores (y sin warnings deprecados) |
| 4 | `plan` exit code `2`, `Plan: 1 to add, 0 to change, 0 to destroy.` |
| 5 | Plan JSON: una sola `create`, sin `delete` ni `update` |
| 6 | **No existe `terraform.tfstate`** y `terraform state list` está vacío |
| 7 | El listado de namespaces del cluster es **idéntico** antes y después |
| 8 | Configuración sin `apply`, kubeconfig referenciado (no copiado), estado ignorado |

La respuesta es re-ejecutable: `init` y `plan` se repiten sin acumular basura.

---

## 6. Errores típicos que evita este ejercicio

- **`Error: Invalid provider configuration / no configuration files`** → falta
  `terraform init`.
- **`Error: Unsupported argument / missing required argument`** → el provider no
  está declarado en `required_providers`.
- **`Warning: Deprecated Resource`** → usar `kubernetes_namespace_v1` en el
  provider 3.x.
- **`Error: Failed to query available provider packages`** → sin red o mal
  `TF_PLUGIN_CACHE_DIR`.
- **Estado huérfano** → alguien borró `terraform.tfstate` o lo regeneró: el
  siguiente `apply` intentará crear lo que ya existe.

---

## 7. Limpieza

```bash
bash cleanup/07_infraascode/02_lab_terraform_estado_y_provider_kubernetes.cleanup.sh
```

- Primera vez: elimina `/tmp/lab-infra-tf-estado` y recuerda que **no hubo apply**.
- Segunda vez: responde que no existe y no consulta nada más (idempotente).
- Si encontrara un `terraform.tfstate` (algo que nunca debió existir aquí), se
  **niega a borrar** y pide inspección manual.
- **No borra** Terraform, el plugin cache, el kubeconfig ni toca el cluster.

---

## 8. Qué sigue en el módulo

- `03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy`: cómo se habría
  creado el cluster por IaC, un namespace real con `prevent_destroy = true` y
  reuso de namespaces existentes con `data` + `for_each`.
- `04_lab_terraform_modulos_outputs_y_destruccion_segura`: módulos, outputs y
  destrucción controlada.
