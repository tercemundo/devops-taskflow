# Guion — Lab 00: Helm intro, parametrización y repo OCI

## 1. Qué es Helm y por qué lo necesitamos

Kubernetes es potente, pero administrar manifiestos YAML manualmente se vuelve
tedioso y propenso a errores. Helm es la respuesta: el package manager de
Kubernetes, comparado con lo que apt es para Debian.

Helm nos da tres cosas principales. Primero, empaquetamos nuestros manifiestos
en un chart versionado, como un paquete de software. Segundo, parametrizamos
con un archivo values.yaml, lo que significa que una sola plantilla puede
generar configuraciones para desarrollo, staging y producción sin duplicar
código. Tercero, instalamos, actualizamos y hacemos rollback con un solo
comando.

La estructura de un chart es simple. Chart.yaml define la metadata: nombre,
versión y tipo. values.yaml contiene los valores por defecto. El directorio
templates contiene las plantillas Go que se renderizan a YAML válido. Y
helpers.tpl define funciones reutilizables.

## 2. Precedencia de values y registry OCI

El concepto más importante de Helm es la precedencia de values. Cuando
Helm resuelve un valor, usa esta jerarquía de menor a mayor prioridad:
primero los defaults del values.yaml del chart, después un archivo externo
con -f, y finalmente --set para valores inline. Esto significa que --set
siempre gana, -f gana sobre los defaults, y los defaults son la base.

Para distribuir charts, Helm soporta registries OCI, el estándar de
contenedores. Gitea incluye un registry OCI integrado, lo que significa que
podemos hacer push y pull de charts directamente desde nuestro Gitea local.
El comando helm push sube el paquete .tgz al registry, y helm pull lo
descarga de vuelta. Usamos --plain-http porque Gitea corre sin TLS en este
entorno de laboratorio.

## 3. Ejecución del laboratorio

El laboratorio genera un chart mínimo con un error intencional: falta
"type: application" en el Chart.yaml. Nuestra primera tarea es corregirlo.

Después ejecutamos helm lint para verificar la sintaxis, y helm template
para ver cómo se renderiza el chart. Practicamos la precedencia con --set
y -f, verificando que --set siempre tiene máxima prioridad.

Instalamos el chart en un namespace dedicado, lo empaquetamos con helm
package, y lo publicamos en el registry OCI de Gitea con helm push. Para
completar el ciclo, hacemos helm pull para descargar el chart de vuelta y
verificamos que el archivo es idéntico al original.

Finalmente limpiamos todo: desinstalamos el release, borramos el namespace
y el directorio local. El patrón de resultado es TODAS LAS VERIFICACIONES
PASARON, confirmando que el ciclo completo de Helm funcionó de punta a punta.
