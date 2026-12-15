# Guion — `05_lab_registry_privado_push_pull` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio cinco: registro privado de imágenes. Hasta ahora las imágenes
vivían sólo en la máquina donde se construyeron. El objetivo es montar un
registro propio, publicar una imagen y consumirla como si fuéramos otro
desarrollador con otra máquina, que es exactamente cómo funciona un equipo
real.

## 2. La solución paso a paso

La solución levanta el registro privado en el puerto local, construye la
imagen propia desde su Dockerfile y la etiqueta apuntando al registro. La
publica con push, después la borra del daemon para simular la otra máquina y
la recupera con pull. Para cerrar, ejecuta la imagen bajada del registro y
mira el digest, que es el identificador inmutable del contenido y cambia
cada vez que la imagen cambia.

## 3. Verificación y cierre

Las verificaciones confirman que el push y el pull funcionaron, que la imagen
recuperada corre y que el digest coincide con el publicado. La limpieza borra
la imagen, el registro y su almacenamiento. En el próximo laboratorio vemos
las variables de entorno, el archivo de entorno y el orden de prelación.
