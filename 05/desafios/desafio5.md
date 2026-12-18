MÓDULO 05 · INFRASTRUCTURE AS CODE

05_lab_ansible_roles_plantillas_y_factos
Desafío · 05_lab_ansible_roles_plantillas_y_factos

Objetivo
Resolver el ejercicio 05_lab_ansible_roles_plantillas_y_factos del módulo 05. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-ansible-roles

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Roles: encapsular playbooks en unidades reutilizables
Un rol es un directorio con una convención fija de archivos:
playbooks/roles/
├── paquete/
│
└── tasks/main.yml
# instalación del paquete del SO
└── tarea_web/
├── defaults/main.yml
# valores por defecto (mínima precedencia)
├── handlers/main.yml
# acciones notificadas (sólo si cambian)
├── tasks/main.yml
# directorio, plantilla, reporte de facts
└── templates/index.html.j2 # plantilla Jinja2

playbooks/site.yml los apila en orden:
- name: Desplegar la aplicación de TaskFlow con roles
hosts: all
gather_facts: true
roles:
- role: paquete
- role: tarea_web

# primero: el paquete del sistema
# después: la plantilla que lo referencia

ansible.cfg fija roles_path = ./playbooks/roles para que Ansible encuentre los roles sin rutas

absolutas.

Instalar un paquete del sistema operativo
playbooks/roles/paquete/tasks/main.yml :
- name: Instalar el paquete del sistema operativo
ansible.builtin.apt:
name: "{{ paquete_sistema }}"
# sl (desde group_vars)
state: present
update_cache: true
become: true
# apt necesita root
register: paquete_instalacion
- name: Verificar con dpkg que el paquete quedó instalado
ansible.builtin.command:
cmd: "dpkg-query -W -f=${Status} {{ paquete_sistema }}"
become: true
changed_when: false
# sólo lee, no cambia nada
register: paquete_estado
when: not ansible_check_mode
# en --check no se ejecutan comandos
- name: Confirmar que dpkg lo reporta como instalado
ansible.builtin.assert:
that:
- "'install ok installed' in paquete_estado.stdout"
when: not ansible_check_mode

Puntos clave:
TemaDetalle state: present Declarativo: instala si falta, no reinstala si ya está become: true Sólo
en esta tarea: ansible.cfg tiene become = False por defecto; se escala lo mínimo y de forma
explícita changed_when: false dpkg-query es una lectura: sin eso, marcaría changed eternamente
when: not ansible_check_mode En --check el módulo command no corre: sin esto, el assert fallaría

con un stdout vacío register + assert Verificación de estado real, no confianza ciega en el
módulo
Marca de propiedad del paquete (lo que permite limpiar sin daño):
- name: Registrar que este lab instaló el paquete del sistema
ansible.builtin.copy:
dest: "{{ lab_dir }}/state/paquete-instalado-por-el-lab"
content: "{{ paquete_sistema }} instalado por 05_lab_ansible_roles_plantillas_y_factos\n"
when: paquete_instalacion is changed and not ansible_check_mode

La marca sólo se escribe si esta corrida instaló el paquete ( apt informó changed ). Si sl ya
venía instalado de antes, no hay marca y el cleanup no lo toca.

Plantillas Jinja2 y facts
playbooks/roles/tarea_web/templates/index.html.j2 :
<title>{{ tarea_web_banner }} {{ app_version }}</title>
<h1>{{ tarea_web_banner }} {{ app_version }}</h1>
<p>Host: {{ ansible_hostname }}</p>
<p>Sistema: {{ ansible_distribution }} {{ ansible_distribution_version }}</p>
<p>Puerto: {{ web_port }}</p>
<p>Python: {{ ansible_python.version.major }}.{{ ansible_python.version.minor }}</p>
<p>Paquete instalado: {{ paquete_sistema }}</p>

Facts ( ansible_* ): se recolectan con gather_facts: true al inicio
de la jugada. Son datos reales del host leídos por el módulo setup .
Variables ( web_port , app_version , paquete_sistema ): de
group_vars/all.yml ; tarea_web_banner y tarea_web_dir de los defaults/ del rol.

El task usa ansible.builtin.template y notifica al handler
Recargar aviso de plantilla , que sólo corre si la plantilla cambió.

Salida real del render (versión abreviada):
<title>TaskFlow 1.0.0</title>
<h1>TaskFlow 1.0.0</h1>
<p>Host: machine1</p>
<p>Sistema: Zorin OS 18</p>
<p>Puerto: 8080</p>

Y el reporte de facts ( web/facts.json ):
{
"distribution": "Zorin OS",
"distribution_version": "18",
"python": "3.12",
"hostname": "machine1"
}

Naming del perfil production : ansible-lint exige que las variables
definidas dentro de un rol lleven el prefijo del rol

( tarea_web_* , paquete_* en los register ). Por eso se usan
tarea_web_dir / tarea_web_banner y paquete_estado / paquete_instalacion .

Ejecución e idempotencia
cd /tmp/lab-infra-ansible-roles
VENV=/home/devops/devops-taskflow-tools/venvs/ansible
$VENV/bin/ansible-playbook --syntax-check playbooks/site.yml
$VENV/bin/ansible-lint playbooks/site.yml
# 0 failure(s), production
$VENV/bin/ansible-playbook playbooks/site.yml
# 1ª pasada
$VENV/bin/ansible-playbook playbooks/site.yml
# 2ª pasada: changed=0
$VENV/bin/ansible-playbook playbooks/site.yml --check

Salidas reales:
1ª pasada:
2ª pasada:
--check:

ok=8 changed=4 unreachable=0
ok=7 changed=0 unreachable=0
changed=0 failed=0

failed=0
failed=0

changed=4 en la primera pasada: instalación del paquete, directorio, plantilla y facts. La segunda

da changed=0 : idempotencia. En --check , las tareas de verificación con when: not
ansible_check_mode se omiten ( skipped=1 ) y nada falla.

Validación con las respuestas
bash 05/scripts/05_lab_ansible_roles_plantillas_y_factos.sh
REQUIRE_ANSIBLE_LINT=1 \
bash 05/soluciones/05_lab_ansible_roles_plantillas_y_factos.answers.sh

Salida final:
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario y toolchain 1Roles, handlers, plantilla, orden en site.yml , become sólo
en paquete , marca del paquete con when ... is changed 2 --syntax-check ; ansible-lint → 0
failure(s) (con REQUIRE_ANSIBLE_LINT=1 ) 31ª pasada real: failed=0 , changed >= 1 , handler
ejecutado 4 sl instalado ( dpkg + binario en PATH) y marca dejada si la instaló el lab 5Plantilla con
hostname, distribución y puerto reales; facts.json válido 62ª pasada: changed=0 7 --check sin
failed y sin cambios 8Sin sudo fuera de apt, sin secretos, sin credenciales, rutas acotadas
Es re-ejecutable (corridas consecutivas verificadas, con y sin lint).

Qué sigue en el módulo
06_lab_ansible_vault_idempotencia_y_lint : Ansible Vault, bloques
block/rescue/always , changed=0 estricto y lint.

devops-taskflow · módulo 05 · 05_lab_ansible_roles_plantillas_y_factos

