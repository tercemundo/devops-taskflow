# Guion — Lab 01: Chart de Helm propio, lint, template, install, upgrade y rollback

## 1. Estructura del chart y helpers

En este laboratorio vamos a construir un chart de Helm completo desde cero.
El chart tiene la estructura estándar: Chart.yaml con metadata, values.yaml
con los defaults, y un directorio templates con las plantillas Go.

Un punto clave son los helpers en _helpers.tpl. Definimos funciones para
generar el nombre del release, las labels estándar y el selector del
Deployment. El selector debe ser estable, es decir, no puede cambiar entre
versiones, porque Kubernetes no permite actualizar un Deployment si cambia
su selector. Por eso usamos .Release.Name en lugar de una etiqueta que
podría variar.

El Chart.yaml distingue entre version: la versión del chart, y appVersion:
la versión de la aplicación. Son conceptos diferentes que suelen confundirse.

## 2. Lint, template y el checksum del ConfigMap

Antes de tocar el cluster, validamos con helm lint y helm template. El lint
verifica sintaxis, y el template renderiza las plantillas a YAML válido sin
aplicar nada. Esto nos permite revisar qué se va a crear antes de crearlo.

Un patrón importante es el checksum del ConfigMap. Agregamos una anotación
checksum en el Deployment que incluye el hash del ConfigMap renderizado.
Cuando el ConfigMap cambia, el checksum cambia, lo que fuerza un rollout
automático del Deployment. Sin esto, los pods no se reiniciarían para
recoger la nueva configuración.

## 3. Install, upgrade y rollback

Instalamos el release con helm install en el namespace taskflow-helm.
Después hacemos un upgrade con values-prod.yaml, que cambia las réplicas
y la imagen. El upgrade genera una nueva revisión en el historial.

Luego hacemos helm rollback para volver a la revisión anterior. El rollback
restaura los valores originales: las réplicas vuelven a su valor inicial y
la imagen vuelve a la versión anterior. Esto demuestra el poder del
versionado de Helm: cada cambio es reversible.

Finalmente verificamos que todo funciona con helm status, helm history y
kubectl get pods. El cleanup desinstala el release y borra el namespace
con el token de confirmación correspondiente.
