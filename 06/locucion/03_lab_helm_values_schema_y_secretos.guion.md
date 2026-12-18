# Guion — Lab 03: Values schema y secretos

## 1. Values schema: el contrato y precedencia de values

En este laboratorio aprendemos a validar los values de un chart con
values.schema.json. Este archivo es un contrato: define qué campos
existen, qué tipos tienen y qué valores son válidos. Si alguien
intenta instalar el chart con un valor inválido, Helm rechaza la
instalación antes de tocar el cluster. El schema usa el estándar JSON
Schema: definimos tipos, valores mínimos y máximos, y enumeraciones
para campos como el tipo de servicio. Esto previene errores comunes
como pasar un número donde se espera un string, o un puerto fuera de
rango.

Aquí también vemos la precedencia completa de values en cuatro niveles:
primero values.yaml del chart, segundo la validación con values.schema.json,
tercero archivos externos con -f, y cuarto --set con máxima prioridad.
El schema se aplica a la combinación final de todos los niveles, lo que
significa que la validación es siempre la última barrera antes del
despliegue.

## 2. Secretos: nunca dentro del chart

La lección más importante de este lab es que los secretos nunca deben
estar dentro del chart. Un chart es un paquete versionado que se publica
en repositorios. Si incluyes un secreto en el chart, queda en el historial
de Git, en los paquetes .tgz, y en cualquier lugar donde se copie el
chart. La práctica correcta es usar Kubernetes Secrets creados fuera del
chart, o integraciones como Vault. En este lab, el chart recibe el secreto
como un valor externo que se pasa en el momento de la instalación, nunca
hardcodeado en los templates.

## 3. Validación y limpieza

Verificamos que el schema rechaza valores inválidos, que la precedencia
funciona correctamente, y que los secretos no están en ningún archivo del
chart. El cleanup borra el namespace con el token de confirrmación y
elimina el directorio local. El patrón de resultado confirma que todo
el ciclo de validación, precedencia y manejo seguro de secretos funcionó.
