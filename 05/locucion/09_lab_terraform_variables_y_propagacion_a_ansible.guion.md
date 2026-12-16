# Guion — `09_lab_terraform_variables_y_propagacion_a_ansible` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio nueve del módulo de infraestructura como código. Retomamos la
integración entre Terraform, Docker, Ansible y SSH del ejercicio anterior,
pero ahora el objetivo es otro: sacar todos los valores concretos del código
y llevarlos a un fichero de variables propio. La idea de fondo es que quien
quiera levantar el mismo escenario con otro nombre, otra imagen u otro
usuario no tenga que tocar la configuración, sino solamente el fichero. De
paso vemos cómo cada variable se declara con su tipo, su descripción y su
propia validación, y cómo Terraform se niega a aplicar una configuración
inválida antes de crear nada.

## 2. La solución paso a paso

El fichero de variables queda como el único sitio editable: ahí están el
nombre del contenedor, la imagen, el puerto publicado, la dirección donde se
expone, el usuario que va a conectarse, el mensaje que se escribe al entrar
y las etiquetas de clasificación. El archivo principal, en cambio, no repite
ningún valor concreto: sólo declara qué se necesita, con validación. Una de
esas validaciones prohíbe exponer el servicio en todas las interfaces y otra
descarta los puertos privilegiados; el video las rompe a propósito para
mostrar que el plan se niega a avanzar.

Después viene la parte interesante del ejercicio: la propagación. Terraform
publica lo que resolvió mediante sus salidas, y el script toma esos valores
para escribir el inventario y el playbook de Ansible. Así, el archivo de
configuración de Ansible no está escrito a mano: sale del mismo fichero de
variables que definió el contenedor. Si alguien cambia un valor y vuelve a
aplicar, cambian las salidas y se regeneran también los archivos de Ansible.

Con eso armado, Ansible entra por el motor de contenedores, instala el
servidor SSH, crea el usuario que definió el fichero, copia la clave pública
y deja escrito el mensaje que definió el fichero. Como el contenedor no
tiene sistema de inicio, arranca el servicio a mano y verifica que responda.
La primera pasada informa cambios reales y la segunda informa cero cambios,
que es la prueba de que la configuración quedó estable.

## 3. Verificación y cierre

La validación final es cruzada: el script compara el valor del fichero de
variables, la salida publicada por Terraform, lo que quedó escrito en los
archivos de Ansible y lo que el contenedor real está ejecutando. Los cinco
parámetros tienen que coincidir en los cuatro lugares. Después se entra por
SSH con la clave del ejercicio, con el usuario y el mensaje que salieron del
fichero, y se confirma que las dos vías dejan el mismo texto.

La respuesta autoverificable recorre ocho grupos de comprobaciones: que el
fichero sea el único sitio editable, que la configuración principal no
esconda valores, que las salidas coincidan con el fichero, que los archivos
de Ansible salgan de esas salidas, que el contenedor respeta todo, que las
pasadas den instalación y después cero cambios, que las validaciones
rechacen configuraciones rotas y que ningún contenedor ajeno se haya
tocado. La limpieza cierra el ciclo mostrando el objeto exacto, pidiendo
confirmación y destruyendo lo que creó este lab con Terraform.
