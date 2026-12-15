# Guion — `08_lab_healthcheck_restart_y_diagnostico` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio ocho: salud y auto-sanación de contenedores. El objetivo es
aprender a decirle a Docker cómo comprobar que la aplicación sigue viva,
qué pasa cuando la dependencia cae, y qué hacer cuando el contenedor entra
en un ciclo de reinicios. Es la línea entre un despliegue que se recupera
solo y uno que hay que rescatar a mano.

## 2. La solución paso a paso

La solución construye y levanta el contenedor con una política de reinicio,
espera a que la comprobación de salud dé por buena la aplicación y después
mata la dependencia para mostrar cómo el estado pasa a enfermo sin que el
contenedor se reinicie. Luego levanta una aplicación que se crashea a
propósito para ver el ciclo de reinicio en acción, y cierra con el diagnóstico:
los comandos que hay que mirar cuando algo anda mal.

## 3. Verificación y cierre

Las verificaciones confirman que la salud se evaluó, que el estado enfermo
se reflejó correctamente y que la política de reinicio se aplicó. La limpieza
baja todo. En el último laboratorio del módulo vemos logs, rotación y métricas
de runtime.
