# Guion — `04_lab_save_load_y_export_import` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio cuatro: mover imágenes de una máquina a otra. El objetivo es
entender las dos vías de transferencia y, sobre todo, en qué se diferencian:
una transporta la imagen completa y la otra se queda sólo con el sistema de
archivos. La distinción es la que define si el resultado vuelve a ser una
imagen ejecutable o sólo un volcado de archivos.

## 2. La solución paso a paso

La solución construye la imagen que se va a transferir y la exporta a un
archivo con el método que conserva capas, configuración e historial. Después
inspecciona ese archivo sin necesidad de Docker, la borra del daemon para
simular otra máquina, y la restaura completa. Cierra con el método alternativo,
que sólo voltea el filesystem, mostrando lo que se gana y lo que se pierde en
cada camino.

## 3. Verificación y cierre

Las verificaciones confirman que la imagen restaurada corre igual que la
original y que el volcado de filesystem tiene los archivos pero no la
configuración. La limpieza borra imágenes y archivos temporales. En el próximo
laboratorio montamos un registro privado para publicar y consumir imágenes.
