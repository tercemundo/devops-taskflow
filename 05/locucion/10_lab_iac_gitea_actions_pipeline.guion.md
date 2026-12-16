# Guion — `10_lab_iac_gitea_actions_pipeline` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio diez del módulo de infraestructura como código: el mismo
ejercicio de los laboratorios ocho y nueve (Terraform crea un contenedor
sin SSH, Ansible lo instala por el motor de contenedores y se entra por
SSH a escribir el mensaje) ahora vive en un repositorio de Gitea y se
lanza como un **pipeline de Actions**, disparado manualmente con
`workflow_dispatch`. La idea de la inducción es mostrar cómo se estructura
un pipeline de infraestructura como código: código versionado (Terraform,
Ansible), datos en un fichero de variables, propagación de outputs a
Ansible, instalación efímera del toolchain en el runner, y destrucción
garantizada al final aunque falle un paso anterior.

## 2. La solución paso a paso

El escenario genera un repositorio completo: el workflow de Gitea en
`.gitea/workflows/iac-pipeline.yml`, la configuración de Terraform en
`iac/` con su fichero de variables `lab.tfvars` como único sitio editable,
el playbook de Ansible versionado en `ansible/playbook.yml`, y el script
`bin/propagar.sh` que hace de puente leyendo los outputs de Terraform y
escribiendo el inventario que Ansible consume.

El workflow tiene un único disparador: `workflow_dispatch`. Nada corre en
`push` ni en `pull_request`. El runner del curso es un DinD aislado que no
trae Terraform ni Ansible, así que el primer paso real del pipeline instala
su propio toolchain: baja Terraform verificando el SHA256, arma un
virtualenv con ansible-core y las colecciones `community.docker` y
`ansible.posix`. También genera una clave SSH efímera que nunca se
versiona.

Con el toolchain listo, Terraform hace `init`, `validate`, `plan` y `apply`
con `-var-file=lab.tfvars`. El contenedor nace sin SSH (el video lo
verifica: puerto 22 cerrado, `sshd` no instalado). Luego `bin/propagar.sh`
lee los outputs y escribe `ansible/inventory.yml`. Ansible corre dos veces:
la primera instala `openssh-server`, crea el usuario, copia la clave y
arranca `sshd` (changed=5); la segunda confirma idempotencia (changed=0).

El paso de verificación entra por SSH con la clave del job, escribe el
mensaje que definió `lab.tfvars` y lo lee de vuelta para confirmar. El
último paso, marcado con `if: always()`, destruye lo creado con
`terraform destroy` y comprueba que no queda ningún contenedor con el label
del lab en el DinD del runner.

## 3. Verificación y cierre

La respuesta autoverificable comprueba todo: que el repo exista en Gitea
con la descripción correcta, que el workflow tenga la estructura esperada
y **no** tenga triggers automáticos, que el pipeline dispare y termine en
success, que los logs contengan cada hito (plan, apply, propagación,
ansible×2, SSH, destroy), y que el cleanup borre tanto el escenario local
como el repo remoto (opt-in con `--yes`). Termina con:

```
RESULTADO: TODAS LAS VERIFICACIONES PASARON
```

La limpieza cierra el ciclo: muestra el objeto exacto a borrar, pide
confirmación y elimina el escenario local y, si se pidió, el repositorio
remoto vía API de Gitea.