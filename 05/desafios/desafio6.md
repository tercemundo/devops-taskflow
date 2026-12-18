MÓDULO 05 · INFRASTRUCTURE AS CODE

06_lab_ansible_vault_idempotencia_y_lint
Desafío · 06_lab_ansible_vault_idempotencia_y_lint

Objetivo
Resolver el ejercicio 06_lab_ansible_vault_idempotencia_y_lint del módulo 05. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-ansible-vault

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Ansible Vault: cifrar variables
group_vars/all/vaulted.yml (así se ve en disco):
$ANSIBLE_VAULT;1.1;AES256
353239373434626164...

Y en claro, sólo para entenderlo:
vault_demo_app_key: "demo-no-real-0000"
vault_demo_sistema_origen: "generador-del-lab"

Puntos clave:
TemaDetalle Convención de nombresLas variables cifradas se prefijan con vault_ : se ve de un
vistazo cuáles están protegidas Ubicación group_vars/all/ es un directorio: todos sus archivos se
cargan para el grupo all . (Un archivo vaulted.yml suelto no se cargaría: sólo se auto-cargan los
que coinciden con el nombre de un grupo) Contraseña .vault-password-file (0600) dentro del
escenario, referenciada en ansible.cfg con vault_password_file = Cifrado ansible-vault encrypt
--encrypt-vault-id default --vault-password-file … Descifrado ansible-vault view (sin mostrar el
valor), o automático al ejecutar el playbook
cd /tmp/lab-infra-ansible-vault
VENV=/home/devops/devops-taskflow-tools/venvs/ansible
# Sólo comprobar que es legible, sin mostrar el contenido:
$VENV/bin/ansible-vault view --vault-password-file .vault-password-file \
group_vars/all/vaulted.yml > /dev/null && echo 'vault legible'

El playbook usa la variable cifrada con un assert que no imprime el valor:
- name: Verificar que la variable cifrada está definida
ansible.builtin.assert:
that:
- vault_demo_app_key is defined
- vault_demo_app_key | length > 0
success_msg: "variable cifrada disponible (valor no mostrado)"

Bloques `block` / `rescue` / `always`
Estructura de playbooks/site.yml :

tasks:
- name: Crear el directorio de la aplicación
ansible.builtin.file: { ... }

# FUERA del block

- name: Bloque principal de despliegue
block:
- assert (variable cifrada)
- copy (config.yml)
- stat (registro)
- fail cuando forzar_fallo = true
- assert (resultado)
rescue:
- debug: "RESCATE EJECUTADO: se activó la contingencia"
- copy (contingencia.txt)
always:
- copy (auditoria.txt)
# SIEMPRE corre

BloquéCuándo correPara qué sirve block En orden; si uno falla, salta a rescue Agrupar tareas con
una semántica de "todo o contingencia" rescue Sólo si el block fallóManejar el error: notificar,
dejar contingencia, reintentar always Siempre, haya fallo o noAuditoría, limpieza, liberar bloqueos
Notas importantes:
El directorio se crea antes del block : si el block fallara en su
primera tarea, rescue y always necesitan dónde escribir.
Con -e forzar_fallo=true el fail salta el resto del block y entra el
rescue ; el playbook termina con exit 0 porque el error fue manejado.
rescued=1 en el recap es la señal de que rescue corrió;
failed=0 es innegociable.

Idempotencia estricta
$VENV/bin/ansible-playbook playbooks/site.yml
# 1ª pasada
$VENV/bin/ansible-playbook playbooks/site.yml
# 2ª pasada
$VENV/bin/ansible-playbook playbooks/site.yml -e forzar_fallo=true

# demostración

Salidas reales:
1ª pasada: ok=6 changed=3
2ª pasada: ok=6 changed=0
rescue:
ok=7 changed=1
tras rescue: ok=6 changed=0

failed=0
failed=0
failed=0
failed=0

skipped=1
skipped=1
skipped=0
skipped=1

rescued=0
rescued=0
rescued=1
rescued=0

← estricto
(exit 0)

changed=3 en la primera: directorio, config.yml y auditoria.txt .
changed=0 en la segunda: idempotencia estricta.
skipped=1 es el fail con forzar_fallo=false (condición falsa).

Después del rescue, la pasada normal vuelve a changed=0 .

Lint (perfil `production`)
$VENV/bin/ansible-playbook --syntax-check playbooks/site.yml
$VENV/bin/ansible-lint playbooks/site.yml

Passed: 0 failure(s), 0 warning(s) in 1 files processed of 1 encountered.
Profile 'production' was required, and it passed.

El perfil production exige, entre otras cosas: FQCN completo ( ansible.builtin.* ), nombres de
tarea en mayúscula inicial, mode explícito en file / copy , y sin comandos crudos. El nombre en
minúscula ( provocar un fallo… ) rompía name[casing] : quedó corregido.

Validación con las respuestas
bash 05/scripts/06_lab_ansible_vault_idempotencia_y_lint.sh
REQUIRE_ANSIBLE_LINT=1 \
bash 05/soluciones/06_lab_ansible_vault_idempotencia_y_lint.answers.sh

Salida final:
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario y toolchain 1Vault cifrado (encabezado $ANSIBLE_VAULT ), sin texto
plano, permisos 0600, descifrable sin mostrar valor, sin secretos en vars.yml 2 block + rescue
+ always , forzar_fallo , sin become , sin shell / command 3 --syntax-check ; ansible-lint → 0
failure(s) (con REQUIRE_ANSIBLE_LINT=1 ) 41ª pasada changed >= 1 ; 2ª pasada changed=0 5 -e
forzar_fallo=true → exit 0, RESCATE EJECUTADO , rescued=1 , contingencia + auditoría; después
changed=0 6La contraseña no aparece en ningún log, rutas acotadas, archivos ignorados por git
Corridas verificadas: 2 seguidas + ciclo frío + tras cleanup.

Qué sigue en el módulo
Con este lab cierra 05_iac : 6 ejercicios de Terraform y Ansible (01–06) con generadores,
soluciones y cleanups.

devops-taskflow · módulo 05 · 06_lab_ansible_vault_idempotencia_y_lint

