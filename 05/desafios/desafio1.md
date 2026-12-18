MÓDULO 05 · INFRASTRUCTURE AS CODE

01_lab_ansible_adhoc_inventario_y_playbook
Desafío · 01_lab_ansible_adhoc_inventario_y_playbook

Objetivo
Resolver el ejercicio 01_lab_ansible_adhoc_inventario_y_playbook del módulo 05. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-ansible

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Inventario, patrón de hosts y variables
inventory.yml describe un único host local dentro de un grupo nombrado:
all:
children:
lab:
hosts:
infra-local-01:
ansible_connection: local

Tres ideas importantes:
ConceptoDónde vive en este labPor qué importa Inventario inventory.yml Fuente de verdad de
quiénes son los hosts Variables por grupo group_vars/all.yml Ansible las carga solas al estar junto
al inventario Patrón de hosts all , lab o infra-local-01 Los comandos ad-hoc exigen un patrón
Ansible busca group_vars/ relativo al archivo de inventario, por eso no hace falta vars_files en el
playbook. Las variables del lab son deliberadamente triviales y no contienen secretos (las
respuestas verifican que no haya claves con apariencia de password , token o secret ).
ansible.cfg fija el comportamiento reproducible del ejercicio:
inventory = ./inventory.yml
interpreter_python = auto_silent
host_key_checking = False
...
[privilege_escalation]
become = False

Comandos ad-hoc
Un comando ad-hoc ejecuta una tarea sobre un patrón de hosts, sin playbook. El patrón es
obligatorio: sin él, ansible devuelve error: the following arguments are required: pattern .
cd /tmp/lab-infra-ansible
VENV=/home/devops/devops-taskflow-tools/venvs/ansible
$VENV/bin/ansible all -m ansible.builtin.ping
$VENV/bin/ansible all -m ansible.builtin.setup -a 'filter=ansible_distribution'
$VENV/bin/ansible all -m ansible.builtin.file -a 'path=/tmp/lab-infra-ansible/adhoc
state=directory mode=0755'

Salida real del primero:
infra-local-01 | SUCCESS => {
"ansible_facts": {
"discovered_interpreter_python": "..."
},
"changed": false,
"ping": "pong"
}

Salidas observadas en esta máquina:

setup → "ansible_distribution": "Zorin OS" , "ansible_distribution_major_version": "18" ;
file → "changed": true , "state": "directory" , "mode": "0755" .

Notas:
-m elige el módulo; -a recibe sus argumentos como texto clave=valor .
ping no es ICMP: comprueba que el host responda con Python. Por eso

funciona sin red ni privilegios.
Con ansible.cfg presente, -i es opcional: se usa el inventario por defecto.

El playbook
playbooks/site.yml tiene una sola jugada y cuatro tareas, todas con FQCN ( ansible.builtin.* ),
que es lo que exige el lint:
- name: Preparar la aplicación local de TaskFlow
hosts: all
gather_facts: true
tasks:
- name: Verificar las precondiciones antes de tocar nada
ansible.builtin.assert:
that:
- app_dir is match('^/tmp/')
- app_port | int > 0 and app_port | int < 65536
- ansible_distribution is defined
success_msg: "entorno válido: {{ ansible_distribution }} {{ ansible_distribution_version
}}"
- name: Crear el directorio de despliegue
ansible.builtin.file:
path: "{{ app_dir }}"
state: directory
mode: "0755"
- name: Publicar el banner de versión
ansible.builtin.copy:
src: files/banner.txt
dest: "{{ app_dir }}/banner.txt"
mode: "0644"
- name: Confirmar que el host responde con el módulo ping
ansible.builtin.ping:
data: pong desde {{ inventory_hostname }}

Por qué cada módulo:
1. assert corta el playbook antes de cualquier cambio si el entorno no cumple las precondiciones:
es la forma declarativa de "validar antes de actuar". 2. file garantiza el estado del directorio
(declarativo, no ejecuta mkdir ). 3. copy publica un archivo idéntico a su fuente, con modo
explícito. src es relativo al directorio del playbook, por eso vive en playbooks/files/banner.txt . 4.
ping confirma conectividad de ejecución en el último eslabón.
No hay shell , command ni raw : el lab no ejecuta comandos arbitrarios, y tampoco hay apt ,
service , get_url ni uri .

Primera ejecución e idempotencia
$VENV/bin/ansible-playbook playbooks/site.yml

Primera pasada (estado limpio):
PLAY RECAP *********************************************************************
infra-local-01
: ok=5
changed=2
unreachable=0
failed=0
skipped=0
rescued=0
ignored=0

Segunda pasada, sin tocar nada entre medias:
PLAY RECAP *********************************************************************
infra-local-01
: ok=5
changed=0
unreachable=0
failed=0
skipped=0
rescued=0
ignored=0

changed=2 viene de file (creó el directorio) y copy (publicó el banner). La segunda pasada
reporta changed=0 : ése es el criterio de idempotencia. ok permanece igual porque las mismas
tareas se evaluaron; failed=0 y unreachable=0 son innegociables.

Modo simulación, que además demuestra que no quedaban cambios pendientes:
$VENV/bin/ansible-playbook playbooks/site.yml --check
# ok=5 changed=0 unreachable=0 failed=0

Validación con las respuestas
bash 05/scripts/01_lab_ansible_adhoc_inventario_y_playbook.sh
REQUIRE_ANSIBLE_LINT=1 \
bash 05/soluciones/01_lab_ansible_adhoc_inventario_y_playbook.answers.sh

Salida final:
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

Lo que cubre cada paso:
PasoVerificación 0Escenario y toolchain (regenera con el generador si faltan) 1Inventario local,
group_vars sin secretos, become=False , módulos del playbook y ausencia de shell / command
2 ansible-playbook --syntax-check 3 ansible-lint con 0 failure(s) (exigible con
REQUIRE_ANSIBLE_LINT=1 ) 4Ad-hoc reales: ping → pong , setup → ansible_distribution , file →
changed: true 5Primera pasada real: ok >= 4 , changed >= 1 , unreachable=0 , failed=0
6Artefactos: directorio 0755 , banner 0644 y byte a byte igual a su fuente 7Segunda pasada:
mismo ok , changed=0 y failed=0 8 --check sin cambios pendientes 9Sin sudo , sin módulos de red
y rutas acotadas al escenario
La respuesta es re-ejecutable: en el paso 5 limpia sólo /tmp/lab-infra-ansible/app (con guarda
de ruta) para que la primera pasada vuelva a ser real, y en el paso 4 repite el directorio ad-hoc.

Seguridad y límites del ejercicio
Sin escalada: become = False en ansible.cfg y ningún task lo activa.
Las respuestas fallan si aparece become: true .
Sin red: no hay uri , get_url , git , apt , service ni authorized_key .

Tampoco se usa shell / command / raw .
Sin secretos: group_vars/all.yml sólo tiene variables de demostración.
Sin daño colateral: todo lo escrito vive bajo /tmp/lab-infra-ansible .
El generador y las respuestas se niegan si el directorio existe con una
marca de propiedad ajena (probado: los tres scripts preservan el directorio).

Qué sigue en el módulo
05_lab_ansible_roles_plantillas_y_factos : roles, plantillas Jinja2 y hechos.
06_lab_ansible_vault_idempotencia_y_lint : Ansible Vault, changed=0 y lint.

Labs 02–04: Terraform (estado/provider, kind por IaC con namespace real, y
módulos/outputs/destrucción segura).
devops-taskflow · módulo 05 · 01_lab_ansible_adhoc_inventario_y_playbook

