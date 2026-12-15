# Guion — `07_lab_build_args_labels_y_cache` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio siete: cómo acondicionar la caché de construcción. El objetivo es
entender la diferencia entre los parámetros de construcción y las variables
de ejecución, etiquetar las imágenes con metadata útil y, sobre todo, saber
cuándo se rompe la caché de capas, que es lo que hace lento un build diario.

## 2. La solución paso a paso

La solución arranca con un build inicial con valores por defecto, y después
reconstruye sin cambios para demostrar que usa la caché. Luego toca sólo el
código y muestra que la capa pesada de dependencias sigue cacheada. Sigue con
un build parametrizado, verifica las etiquetas y variables en la imagen
construida, revisa el historial de capas y cierra con una construcción sin
caché para comparar los tiempos.

## 3. Verificación y cierre

Las verificaciones confirman que la caché se reutilizó donde debía, que los
parámetros llegaron a la imagen y que las etiquetas quedaron registradas. La
limpieza borra las imágenes. En el próximo laboratorio vemos salud: health
checks, políticas de reinicio y diagnóstico de contenedores enfermos.
