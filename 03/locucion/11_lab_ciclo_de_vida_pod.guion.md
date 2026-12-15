# Guion — `11_lab_ciclo_de_vida_pod` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio once: el ciclo de vida de un Pod. El objetivo es leer las fases
finales de tres casos típicos, uno que termina bien, uno que falla y uno
que se crashea sin parar, y entender qué conserva el sistema del intento
anterior. El escenario deja los tres casos preparados en un namespace.

## 2. La solución paso a paso

La solución crea los tres Pods y mira la fase final de cada uno. Después
lee sus salidas para ver qué hizo cada programa. Luego revisa los reinicios
y el estado guardado del último intento en el que el contenedor murió, y
muestra cómo recuperar la salida del intento anterior con el registro
guardado. Cierra cambiando la política de reinicio en el Pod que falla, para
ver el mismo error con un comportamiento distinto.

## 3. Verificación y cierre

Las verificaciones confirman que cada caso quedó en su fase esperada, que
los reinicios se registraron y que el registro anterior es recuperable. La
limpieza borra el namespace. En el próximo laboratorio seguimos el viaje
completo del Pod a través de sus eventos.
