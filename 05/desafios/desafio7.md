MÓDULO 05 · INFRASTRUCTURE AS CODE

07_lab_generar_proyecto_ansible_debian
Desafío · 07_lab_generar_proyecto_ansible_debian

Objetivo
Resolver el ejercicio 07_lab_generar_proyecto_ansible_debian del módulo 05. El script
generador deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-ansible-taskflow

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Entender el inventario
cd /tmp/lab-ansible-taskflow
VENV=/home/devops/devops-taskflow-tools/venvs/ansible
$VENV/bin/ansible-inventory -i inventory.yml --graph

debian-staging-01:
ansible_connection: local
db_host: mariadb
db_user: taskuser
app_port: 8080

# corre en ESTA máquina, sin SSH

Detalle importante: como ansible_connection: local , todas las tareas del role
debian_hardening llevan when: ansible_connection != 'local' ⇒ se saltean en

este lab. Es intencional: queremos practicar hardening sin tocar el SSH/firewall real
de la máquina en la que estás parado. El changed=0 final se mide sobre
taskflow_deploy .

Secretos cifrados con Ansible Vault
El generador ya cifró group_vars/prod/vars.yml :
head -1 group_vars/prod/vars.yml
# → $ANSIBLE_VAULT;1.1;AES256 (ilegible)
stat -c '%a %n' .vault-password-file group_vars/prod/vars.yml
# → 600

Descifrar sin mostrar el valor:
$VENV/bin/ansible-vault view --vault-password-file .vault-password-file \
group_vars/prod/vars.yml > /dev/null && echo 'vault legible'

Cómo se hizo (por si querés replicarlo a mano):
# 1) contraseña aleatoria local, 0600
openssl rand -hex 24 > .vault-password-file && chmod 600 .vault-password-file
# 2) escribir el YAML en claro y cifrarlo en el lugar (sin dejar texto plano)
$VENV/bin/ansible-vault encrypt --vault-password-file .vault-password-file \
--encrypt-vault-id default group_vars/prod/vars.yml
# 3) referenciarla en ansible.cfg → vault_password_file = ... (ya está)

Muy importante:
# El secreto NO debe commitearse en claro:
grep -R "demo-root-0000" . && echo "PELIGRO: secreto en claro" || echo "OK"
grep -F '.vault-password-file' .gitignore
# ya ignorado por el generador

Validación estática (`syntax-check` + `ansible-lint`)
cd /tmp/lab-ansible-taskflow
$VENV/bin/ansible-playbook --syntax-check site.yml
$VENV/bin/ansible-lint site.yml

Passed: 0 failure(s), 0 warning(s) in 4 files processed of 4 encountered.
Last profile that met the validation criteria was 'production'.

Variantes útiles:
$VENV/bin/ansible-lint -v site.yml
# verbose
$VENV/bin/ansible-lint --nocolor -p site.yml
# formato path:line:col
$VENV/bin/ansible-playbook --list-tasks site.yml
# tareas resueltas
$VENV/bin/ansible-inventory -i inventory.yml --list

Qué suele marcar y cómo arreglarlo:
ReglaProblemaFix name[casing] Nombre de tarea sin mayúscula inicialRe-escribir el name:
yaml[line-length] Línea > 160 charsPartir la línea fqcn[action-core] Acción sin FQCNUsar
ansible.builtin.* (ya está) risky-file-permissions file / template sin mode: Ya está: "0750" /
"0600" community.general.ufw no resuelveFalta la colecciónEl generador la instala; o ansiblegalaxy collection install community.general

Aplicar: primera pasada y `--check --diff`
Como ansible.cfg define vault_password_file , no hace falta --ask-vault-pass .
# modo simulación (no cambia nada)
$VENV/bin/ansible-playbook site.yml --check --diff
# primera pasada real
$VENV/bin/ansible-playbook site.yml

Salida real de la primera pasada:
TASK [taskflow_deploy : Crear directorio de despliegue]
TASK [taskflow_deploy : Renderizar archivo .env ...]

changed: [debian-staging-01]
changed: [debian-staging-01]

PLAY RECAP *********************************************************************
debian-staging-01 : ok=3 changed=2 unreachable=0 failed=0 skipped=3

skipped=3 son las tareas de debian_hardening (por ansible_connection local ).

Verificar el artefacto renderizado:
ls -l /tmp/opt-taskflow-demo/.env
cat /tmp/opt-taskflow-demo/.env

# -rw------- (0600)

# Generado automaticamente por Ansible para debian-staging-01
# Sistema Operativo detectado: Zorin OS 18
MARIADB_ROOT_PASSWORD=...
MARIADB_DATABASE=taskflow
MARIADB_USER=taskuser
MARIADB_PASSWORD=...
DB_HOST=mariadb
APP_PORT=8080

Jinja2 resolvió los Ansible Facts ( ansible_distribution , ansible_distribution_version ) y las
variables del inventario ( db_user , app_port ).

Idempotencia: segunda corrida con `changed=0`
$VENV/bin/ansible-playbook site.yml

Resultado real:
PLAY RECAP *********************************************************************
debian-staging-01 : ok=3 changed=0 unreachable=0 failed=0 skipped=3

✔ changed=0 → el playbook es idempotente: deja el sistema igual que antes.
Comprobación automática:
$VENV/bin/ansible-playbook site.yml | tee /tmp/run2.log
grep -q 'changed=0' /tmp/run2.log && echo "OK: idempotente" || echo "FALLA"

Clave de idempotencia: usá módulos declarativos ( file , template , apt ,
lineinfile ) en vez de command / shell , porque command siempre devuelve changed .

Validación con las respuestas
bash 05/scripts/07_lab_generar_proyecto_ansible_debian.sh
REQUIRE_ANSIBLE_LINT=1 \
bash 05/soluciones/07_lab_generar_proyecto_ansible_debian.answers.sh

Salida final:
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Escenario, venv, community.general y marca de propiedad 1Roles, handlers,
plantilla con facts, orden en site.yml , vault_password_file , hardening acotado 2Vault cifrado
( $ANSIBLE_VAULT ), sin texto plano, 0600, descifrable sin mostrar valor 3 --syntax-check ; ansiblelint → 0 failure(s) (con REQUIRE_ANSIBLE_LINT=1 ) 41ª pasada changed >= 1 y skipped >= 1 ; 2ª
pasada changed=0 5 .env renderizado con facts reales, 0600, con los valores resueltos 6La
contraseña no aparece en ningún log, rutas acotadas, archivos ignorados por git
Es re-ejecutable (corridas consecutivas verificadas).

Errores comunes
ProblemaCausaSolución couldn't resolve module/action 'community.general.ufw' Falta la
colecciónEl generador la instala; o ansible-galaxy collection install community.general Provided
password for vault could not be validated Contraseña equivocadaUsá .vault-password-file del
escenario; o ansible-vault rekey vars.yml en claroSe olvidó el encrypt El generador ya lo hace; si
no: ansible-vault encrypt skipping: no hosts matched Sin ansible.cfg / -i Corré desde el
escenario (hay ansible.cfg con inventory= ) o usá -i inventory.yml changed=1 siempre en
template Contenido no deterministaFijá mode: y evitá fechas dentro del .j2 Tareas en
skipping when: ansible_connection != 'local' + inventario local Comportamiento esperado del
lab

devops-taskflow · módulo 05 · 07_lab_generar_proyecto_ansible_debian

