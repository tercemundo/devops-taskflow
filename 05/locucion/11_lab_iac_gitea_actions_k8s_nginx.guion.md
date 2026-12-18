# Guion — Lab 11: Pipeline de IaC en Gitea Actions (Terraform + Ansible → k8s)

## 1. Introducción y arquitectura

En este laboratorio vamos a construir un pipeline completo de Infrastructure
as Code en Gitea Actions. El objetivo es que un workflow despliegue un namespace
en nuestro clúster k3d, instale nginx usando Terraform con el kubernetes provider,
personalice el archivo index.html con Ansible usando kubectl exec, verifique que
el mensaje esté servido, y al final destruya todo aunque falle algún paso.

La arquitectura del pipeline tiene diez pasos: barrido previo por label para
limpiar restos, instalación efímera del toolchain (terraform, kubectl, ansible
y las colecciones de Kubernetes), configuración del kubeconfig, inicialización
y aplicación de Terraform, propagación de outputs a variables de entorno,
ejecución del playbook de Ansible, verificación final del mensaje, destrucción
con if always, barrido final, y el mensaje de resultado.

Un punto importante: el runner de Gitea Actions no trae terraform ni ansible
instalados. El pipeline los descarga e instala en cada corrida, lo que toma
alrededor de 40 segundos. Esto demuestra que el pipeline es autocontenido y
no depende del estado del runner.

Otro punto clave: el kubeconfig. El runner corre en un contenedor Docker con
network host, lo que significa que comparte la red del contenedor runner, no
la del host físico. Por eso el lab script ajusta la URL del API server del
k3d para que apunte al gateway de la red del runner, y agrega insecure-skip-tls-verify
porque el certificado del k3d no incluye la IP del gateway.

## 2. Componentes del escenario

El escenario tiene varios archivos importantes.

En el directorio iac encontramos los archivos de Terraform. El versions.tf
declara el provider de Kubernetes versión 2.35. El variables.tf define todas
las variables con tipo, descripción y validación: namespace, nombre del
deployment, imagen, réplicas, tipo de servicio, puerto NodePort y el mensaje
que va a servir nginx. El main.tf crea tres recursos: un namespace, un
deployment con nginx:alpine, y un service de tipo NodePort. El lab.tfvars
contiene los valores concretos de este laboratorio.

En el directorio ansible está el playbook. Tiene tres tareas principales:
primero espera a que el Deployment esté listo usando kubernetes.core.k8s_info,
luego usa kubectl exec para escribir el archivo index.html dentro del pod con
el mensaje que viene de Terraform, y finalmente verifica que el mensaje esté
servido.

El archivo bin/propagar.sh es crucial: lee los outputs de Terraflow y los
escribe en GITHUB_ENV para que estén disponibles en el siguiente step del
pipeline. Sin esto, las variables no persistirían entre steps porque cada step
es un shell nuevo.

El archivo kubeconfig.yaml lo genera el lab script leyendo el kubeconfig del
host y ajustando la URL del API server.

## 3. Ejecución y verificación

Para ejecutar el laboratorio, primero generamos el escenario con el script
del lab. Esto crea todos los archivos en /tmp/lab-infra-tf-k8s-nginx.

Lanzamos la respuesta, que crea el repositorio en Gitea, pushea los archivos,
y dispara el pipeline via workflow_dispatch. Podemos ver el progreso en la
interfaz de Gitea Actions.

El pipeline tarda alrededor de 3 minutos en completarse. Los pasos más lentos
son la instalación del toolchain y la espera de que el Deployment de nginx
esté listo.

Verificamos que todos los checks pasaron: Terraform creó namespace, deployment
y service; Ansible esperó a que el Deployment estuviera listo; kubectl ejecutó
el comando para escribir index.html; la verificación confirmó que nginx sirve
el mensaje "hola mundo desde iac con cicd!"; y al final Terraform destruyó
todos los recursos.

El patrón de resultado es "RESULTADO: TODAS LAS VERIFICACIONES PASARON",
lo que confirma que el pipeline completo funcionó de punta a punta.

Para limpiar, ejecutamos el cleanup con --yes, que borra el escenario local
y el repositorio remoto de Gitea.
