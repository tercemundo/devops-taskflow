MÓDULO 05 · INFRASTRUCTURE AS CODE

04_lab_terraform_modulos_outputs_y_destruccion_segura
Desafío · 04_lab_terraform_modulos_outputs_y_destruccion_segura

Objetivo
Resolver el ejercicio 04_lab_terraform_modulos_outputs_y_destruccion_segura del módulo 05. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-tf-modulos

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada bloque de comandos se
puede copiar tal cual. Al final, el answers.sh del mismo lab verifica automáticamente todos los puntos y devuelve 0 sólo si
todo está bien.

Solución paso a paso
Módulos: encapsular y reutilizar
Un módulo es un directorio con configuración reutilizable: entrada = variables , salida = outputs . Este lab lo usa dos
veces para dos propósitos distintos.
iac/modules/namespace/main.tf (núcleo):
variable "name"
{ type = string }
variable "labels" { type = map(string), default = {} }
variable "create" {
description = "false: sólo se LEE el namespace existente, sin gestionarlo."
type
= bool
default
= true
}
# Recurso gestionado. Se crea sólo si create = true.
resource "kubernetes_namespace_v1" "this" {
count = var.create ? 1 : 0
metadata {
name
= var.name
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

La raíz lo instancia dos veces ( iac/main.tf ):
# Instancia 1: CREA el namespace propio del lab.
module "namespace_lab" {
source = "./modules/namespace"
name
= var.namespace_lab
# taskflow-tf-mod-uno
create = true
}
# Instancia 2: REUSA un namespace que ya existe. Sólo lo lee.
module "namespace_reusado" {
source = "./modules/namespace"
name
= var.namespace_reusado # monitoring
create = false
}

Ideas clave:
source = "./modules/namespace" (relativo a la raíz; en equipo se usaría un

módulo publicado o un repo Git).
count condicional: create = true → un recurso; create = false → un

data source. El mismo código cubre crear y reusar.
Los outputs del módulo se leen desde la raíz como
module.namespace_lab.name .

Outputs
iac/outputs.tf :

output "namespace_creado" { value = module.namespace_lab.name }
output "namespace_reusado" { value = module.namespace_reusado.name }
output "resumen" {
value = {
creado = "${module.namespace_lab.name} (created=${module.namespace_lab.created})"
reusado = "${module.namespace_reusado.name} (created=${module.namespace_reusado.created})"
}
}

Salida real de terraform output :
namespace_creado = "taskflow-tf-mod-uno"
namespace_reusado = "monitoring"
resumen = {
"creado" = "taskflow-tf-mod-uno (created=true)"
"reusado" = "monitoring (created=false)"
}

terraform output -json es consumible por scripts (así lo verifican las respuestas). Los outputs no contienen secretos:
muestran nombres, no credenciales.

`plan -destroy` como ensayo
terraform plan -destroy

Calcula qué se borraría sin ejecutar nada:
# module.namespace_lab.kubernetes_namespace_v1.this[0] will be destroyed
Plan: 0 to add, 0 to change, 1 to destroy.

PuntoDetalle Sólo 1 destrucciónEl namespace del lab; monitoring aparece sólo como lectura de data source No toca
nadaEl namespace sigue Active después del ensayo Con -detailed-exitcode Devuelve 2 si habría cambios (aquí:
destrucciones)
Es el paso previo obligatorio a cualquier destroy : mirar antes de borrar.

`import`: recuperar un objeto real al estado
Si existe un objeto en el cluster pero no en terraform.tfstate (estado perdido, objeto creado a mano), terraform import
lo adopta **sin modificarlo**:
terraform state rm 'module.namespace_lab.kubernetes_namespace_v1.this[0]'
# state rm sólo olvida: el namespace SIGUE en el cluster
terraform import 'module.namespace_lab.kubernetes_namespace_v1.this[0]' taskflow-tf-mod-uno
# Import successful!
terraform plan

# No changes. Your infrastructure matches the configuration.

Secuencia real verificada en este lab:
1. state rm → el recurso sale del estado; el namespace sigue existiendo (el estado no es el objeto). 2. import →
Import successful! con la dirección del recurso y el ID ( taskflow-tf-mod-uno ). 3. plan posterior → No changes : la
configuración y el objeto real coinciden. **Si el plan propusiera cambios tras importar, sería señal de drift** (alguien
modificó el objeto por fuera de Terraform).

Validación con las respuestas
bash 05/scripts/04_lab_terraform_modulos_outputs_y_destruccion_segura.sh
bash 05/soluciones/04_lab_terraform_modulos_outputs_y_destruccion_segura.answers.sh

Salida final:
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario, toolchain, snapshot de namespaces 1Módulo con create / count , dos instancias, outputs, sin
secretos, fmt -check 2 init con módulos descargados; validate sin warnings 3 apply real (o import si el namespace ya
existía sin estado) 4Outputs: created=true para el creado, created=false para el reusado 5 monitoring Active , fuera
del estado, con create = false 6 plan -destroy : exit 2 , 1 to destroy, sólo el namespace del lab, nada ejecutado

7 state rm + import + plan → No changes 8Aislamiento: único agregado taskflow-tf-mod-uno , ninguno eliminado 9Sin
destrucciones en los .tf , kubeconfig no copiado, estado ignorado
Es re-ejecutable (3 corridas + ciclo frío tras regenerar el escenario, con import automático si el namespace quedó sin
estado).

Qué sigue en el módulo
05_lab_ansible_roles_plantillas_y_factos : roles, plantillas Jinja2 y hechos.
06_lab_ansible_vault_idempotencia_y_lint : Ansible Vault, changed=0 y lint.

devops-taskflow · módulo 05 · 04_lab_terraform_modulos_outputs_y_destruccion_segura

