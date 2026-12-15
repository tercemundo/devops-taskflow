# Guion — `06_lab_variables_entorno_e_env_file` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio seis: configuración con variables de entorno. El objetivo es
aprender a pasarle valores a un contenedor sin reescribir la imagen por cada
cambio, y entender qué guardó realmente el daemon cuando se lo pediste. El
tema cierra con la regla de oro: los secretos no se hornean dentro de la
imagen.

## 2. La solución paso a paso

La solución construye una imagen que imprime su propio entorno, pasa
valores de a uno, después muchos juntos desde un archivo, y mira con la
inspección qué quedó guardado de verdad. Después revisa la jerarquía de
prelación entre los distintos métodos y termina en Compose, donde se ven las
dos formas de inyectar configuración y cuándo conviene cada una.

## 3. Verificación y cierre

Las verificaciones confirman que los valores llegaron al proceso, que el
archivo de entorno quedó registrado y que la prelación se respeta. La
limpieza borra el contenedor. En el próximo laboratorio vemos argumentos de
construcción, etiquetas de metadata y el comportamiento de la caché.
