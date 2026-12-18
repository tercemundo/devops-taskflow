MÓDULO 05 · INFRASTRUCTURE AS CODE

03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy
Desafío · 03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy

Objetivo
Resolver el ejercicio 03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy del módulo 05. El script generador deja
el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-tf-namespace

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada bloque de comandos se puede
copiar tal cual. Al final, el answers.sh del mismo lab verifica automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Cómo se habría creado el cluster por IaC (sólo plan)
iac/cluster.tf muestra el bloque que levantaría el cluster, con un local-exec que ejecuta el comando real:
resource "null_resource" "cluster_k3d" {
count = var.crear_cluster ? 1 : 0
provisioner "local-exec" {
command = <<-EOT
set -euo pipefail
# Equivalente con k3d (lo que usa este laboratorio):
k3d cluster create ${var.nombre_cluster} --agents 2 --wait
# Equivalente con kind (binario oficial de Kubernetes):
#
kind create cluster --name ${var.nombre_cluster} --wait 120s
EOT
}
}

Dos decisiones importantes:
crear_cluster = false (defecto y valor del terraform.tfvars ): el

recurso no entra en el plan. El cluster tf-lab ya existe y no se recrea.
Se muestra también la variante con el provider tehcy/kind , comentada para
no descargar providers que este lab no usa.
Resultado del plan: Plan: 1 to add — sólo el namespace, el cluster no aparece.

Namespace con `prevent_destroy = true`
iac/namespace.tf :
resource "kubernetes_namespace_v1" "lab" {
metadata {
name = var.namespace_lab
# taskflow-iac-lab
labels = {
"app.kubernetes.io/managed-by" = "terraform"
"taskflow.lab/owner"
= var.owner
"taskflow.lab/protected"
= "true"
}
annotations = {
"taskflow.lab/created-by" = "terraform-prevent-destroy-demo"
}
}
lifecycle {
prevent_destroy = true
}
}

Reglas de prevent_destroy :
1. Es un booleano literal: no admite variables ni expresiones ( prevent_destroy = var.protegido es un error de validación). 2. Si
alguien intenta terraform destroy , Terraform se niega y el recurso queda en pie:
Error: Instance cannot be destroyed
Resource kubernetes_namespace_v1.lab has lifecycle.prevent_destroy set, but
the plan calls for this resource to be destroyed.

3. Vive en la configuración, no en el estado: por eso el cleanup del lab (que sí debe retirarlo) desactiva la directiva en el .tf
antes del destroy, con el respaldo del archivo, y recién entonces destruye.

Reuso de namespaces existentes
iac/reuse.tf :

data "kubernetes_namespace_v1" "reutilizados" {
for_each = toset(var.namespaces_reutilizados)

# ["monitoring", "taskflow-lab"]

metadata {
name = each.value
}
}

Un data source consulta el cluster durante el plan y **no propone cambios**: no lo crea, no lo modifica y no lo borra. Es la forma
declarativa de reusar infraestructura ajena sin apropiarse de ella.
ElementoAcción en el planEfecto en el cluster resource "kubernetes_namespace_v1" "lab" create Se aplica: 1 namespace nuevo
data "kubernetes_namespace_v1" "reutilizados" lecturaNinguno null_resource.cluster_k3d ( crear_cluster=false )fuera del
planNinguno
Tras el apply , terraform state list muestra:
data.kubernetes_namespace_v1.reutilizados["monitoring"]
data.kubernetes_namespace_v1.reutilizados["taskflow-lab"]
kubernetes_namespace_v1.lab

Sólo un recurso gestionado ( grep -cv '^data\.' = 1); los data sources aparecen como lecturas, no como recursos propios.
Outputs:
cluster_creado_por_iac = false
namespace_creado = "taskflow-iac-lab"
namespaces_reutilizados = {
"monitoring" = "monitoring"
"taskflow-lab" = "taskflow-lab"
}

Ciclo completo del lab
bash 05/scripts/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh
cd /tmp/lab-infra-tf-namespace/iac
terraform init
terraform plan
# Plan: 1 to add (sólo el namespace; el cluster no aparece)
terraform apply
# crea taskflow-iac-lab
terraform destroy
# SE NIEGA: prevent_destroy
terraform apply
# segundo apply: No changes (idempotencia)

Salidas reales verificadas:
apply → Apply complete! Resources: 1 added, 0 changed, 0 destroyed.
destroy → exit distinto de 0, mensaje has lifecycle.prevent_destroy set ,

el namespace sigue Active y el estado sigue gestionándolo.
segundo apply → No changes. Your infrastructure matches the configuration.

Validación con las respuestas
bash 05/scripts/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.sh
bash 05/soluciones/03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy.answers.sh

Salida final:
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario, toolchain y snapshot de namespaces del cluster 1 prevent_destroy literal, cluster con
crear_cluster=false , for_each del reuso, sin secretos, fmt -check 2 init OK con lock file de kubernetes + null ; validate sin
warnings 3Plan: 1 to add ; no incluye null_resource.cluster_k3d ; outputs con monitoring y taskflow-lab 4 apply real (o import
si el namespace ya existía sin estado) 5Estado con 1 recurso gestionado; namespace Active con sus labels 6 destroy falla por
prevent_destroy ; namespace sigue existiendo 7Segundo apply → No changes 8Reuso: outputs correctos; monitoring y taskflowlab intactos y fuera del estado 9Aislamiento: el único namespace agregado es taskflow-iac-lab , ninguno eliminado 10Sin
destrucciones en los .tf , kubeconfig no copiado, estado ignorado por git
La respuesta es re-ejecutable: si el namespace ya existe y su estado se perdió, lo importa antes del apply.

Qué sigue en el módulo
04_lab_terraform_modulos_outputs_y_destruccion_segura : módulos, outputs y

destrucción controlada.

05_lab_ansible_roles_plantillas_y_factos : roles, plantillas Jinja2 y hechos.
06_lab_ansible_vault_idempotencia_y_lint : Ansible Vault, changed=0 y lint.

devops-taskflow · módulo 05 · 03_lab_terraform_kind_por_iac_y_namespace_prevent_destroy

