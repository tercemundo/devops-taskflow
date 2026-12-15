# Guion — `01_lab_volumenes_y_persistencia` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Primer laboratorio de Docker: volumenes y persistencia. El problema de fondo
es que los contenedores son efímeros: si el contenedor muere, lo que estaba
adentro se pierde con él. Acá vemos cómo separar los datos del ciclo de vida
del contenedor, con un volumen nombrado para la base de datos y un montaje de
archivos para inyectar el script de inicialización.

## 2. La solución paso a paso

La solución crea el volumen, levanta MariaDB con el montaje de inicialización
y espera a que termine de arrancar. Después destruye el contenedor entero y
demuestra que el volumen sobrevive: los datos siguen ahí. Para cerrar, monta
de nuevo la base y hace un respaldo completo hacia el directorio del host,
que es la rutina de backup que vas a usar siempre.

## 3. Verificación y cierre

Las verificaciones confirman que el volumen contiene la tabla creada, que el
contenedor nuevo ve los mismos datos y que el respaldo existe y tiene
contenido. La limpieza borra el contenedor y el volumen. En el próximo
laboratorio vemos cómo achicar imágenes: multi-stage builds, usuarios no
root y comparación de tamaños.
