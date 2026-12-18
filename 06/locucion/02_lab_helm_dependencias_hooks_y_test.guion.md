# Guion — Lab 02: Dependencias, hooks y helm test

## 1. Chart paraguas, subcharts y propagación de values

En este laboratorio construimos un chart paraguas que contiene subcharts
locales. Un chart paraguas orquesta otros charts como dependencias.
El chart principal incluye un subchart llamado backend que despliega un
servicio adicional. La estructura es: el chart principal tiene un
directorio charts/ con el subchart dentro, y en Chart.yaml declaramos
la dependencia con su versión y ruta. Helm resuelve estas dependencias
con helm dependency build, que genera un Chart.lock con las versiones
exactas.

Un concepto clave es cómo los values se propagan del chart padre al
subchart. El chart padre puede definir valores globales que el subchart
recibe a través de .Values.global, o puede definir valores específicos
del subchart bajo una clave con el nombre del subchart. Esto permite
parametrizar cada subchart independientemente desde el chart padre.
Por ejemplo, podemos cambiar la imagen del backend sin tocar el chart
del backend directamente.

## 2. Hooks: pre-install, post-install, pre-delete

Los hooks de Helm son scripts que se ejecutan en momentos específicos
del ciclo de vida. Usamos tres hooks: pre-install corre antes de crear
los recursos, post-install corre después de que todo esté desplegado,
y pre-delete corre antes de borrar los recursos durante el uninstall.
Los hooks son útiles para tareas como migraciones de base de datos,
notificaciones o verificaciones pre-deploy. Se definen con la anotación
"helm.sh/hook" en los manifiestos. El hook pre-install crea un ConfigMap
de inicialización, el post-install registra el despliegue, y el
pre-delete limpia recursos antes de que Helm borre el release.

## 3. helm test y limpieza

Helm test nos permite verificar que el despliegue funciona correctamente.
Definimos un pod de test que verifica la conectividad al servicio.
Cuando ejecutamos helm test, Helm lanza el pod, espera a que termine, y
reporta el resultado. Si el test falla, sabemos que algo salió mal en
el despliegue. El cleanup desinstala el release con helm uninstall, que
dispara los hooks pre-delete automáticamente, y borra el namespace con
el token de confirmación correspondiente.
