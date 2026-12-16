# Guion — `08_lab_terraform_docker_ansible_ssh` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio ocho del módulo de infraestructura como código: integración
completa entre Terraform, Docker, Ansible y SSH. La idea de fondo es que
cada herramienta haga exactamente lo que le corresponde. Terraform describe
y crea la infraestructura; Ansible configura lo que hay adentro; y el acceso
final se valida entrando de verdad por el protocolo SSH. El objetivo es
comprobar que las dos piezas conviven sobre el mismo motor de contenedores
sin pisarse, y que el ciclo de vida de lo creado queda bajo control.

## 2. La solución paso a paso

Terraform, con el proveedor oficial de Docker, crea un contenedor a partir
de una imagen de Python ligera: trae el intérprete que Ansible necesita
para conectarse, pero no trae servidor SSH. El contenedor nace con un
comando que lo mantiene vivo y con el puerto veintidós publicado únicamente
en la interfaz de loopback, para que nada quede expuesto a la red. En ese
punto se comprueba algo importante: el servicio no existe todavía y el
puerto está cerrado. Nadie lo instaló dentro de la imagen.

Recién ahí entra Ansible, y lo hace a través del motor de Docker, como si
fuera una ejecución de contenedor, porque el equipo no tiene ninguna ruta
de red hacia adentro todavía. Actualiza el índice de paquetes, instala el
servidor SSH, crea el usuario que va a conectarse, asegura los directorios
que el demonio necesita para dejar su archivo de proceso, genera las claves
del host sólo si faltan y copia la clave pública del ejercicio con el módulo
dedicado para eso. Como el contenedor no tiene sistema de inicio, el
servicio se arranca a mano y después se verifica leyendo el banner que
contesta, con una espera por si tarda un instante en escuchar.

## 3. Verificación y cierre

La validación final ocurre desde el host: se abre una sesión SSH real con
la clave que generó el propio ejercicio, sin contraseña, se confirma el
fingerprint de la clave del contenedor y se escribe el mensaje de prueba
dentro del archivo correspondiente. Después se vuelve a leer desde afuera
para confirmar que el contenido es exactamente el esperado. La segunda
pasada del playbook demuestra la idempotencia con cero cambios, y la
respuesta autoverificable repasa la estructura, el estado de Terraform, el
aislamiento de los contenedores ajenos y la ausencia de credenciales en el
código. La limpieza cierra el ciclo: muestra el objeto exacto que va a
destruir, pide confirmación, ejecuta la destrucción con Terraform y recién
entonces borra el escenario. Todo el material queda en el repositorio:
script, respuesta verificable, guía y esta grabación.
