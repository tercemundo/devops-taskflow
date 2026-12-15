# Guion — `06_lab_dryrun_y_manifiestos` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio cuatro: validar antes de aplicar. El objetivo es distinguir las
dos simulaciones de Kubernetes, que tienen comportamientos distintos, y
aprender a prever qué cambiaría en el clúster sin aplicar nada todavía. Es
la rutina previa a cualquier aplicación en un entorno compartido.

## 2. La solución paso a paso

La solución parte de un namespace y una base vacía para que la prueba sea
repetible, y corre la simulación desde el cliente, que sólo valida el objeto,
y la del servidor, que pasa por la validación real del apiserver. Después
aplica la misma prueba sobre el manifiesto completo y lee lo que el servidor
rellenaría por su cuenta. Sigue con la aplicación real y termina con la
comparación: sin cambios espera éxito, con un cambio de réplicas espera la
diferencia señalada, y nada de eso se aplica.

## 3. Verificación y cierre

Las verificaciones confirman que las simulaciones se comportaron como se
esperaba, que la comparación detectó el cambio y que el clúster quedó con
las réplicas originales. La limpieza borra el namespace. En el próximo
laboratorio vemos cómo el scheduler decide dónde corre cada Pod.
