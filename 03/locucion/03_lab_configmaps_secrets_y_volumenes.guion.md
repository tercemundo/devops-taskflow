# Guion — `03_lab_configmaps_secrets_y_volumenes` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio tres: configuración y secretos. El objetivo es sacar los datos
del manifiesto y llevarlos a objetos propios, de modo que la misma aplicación
sirva en distintos entornos sin reescribirse. El escenario practica los tres
usos: inyectar como variables de entorno, montar como archivo y mantener la
contraseña separada del resto.

## 2. La solución paso a paso

La solución crea el secreto de forma imperativa, con los valores que nunca
deben quedar en el manifiesto. Aclaro lo importante: el contenido viaja
codificado, pero eso no es cifrado, así que el secreto vive en el mismo
árbol de objetos y quien tenga permiso para leerlo tendrá los datos; la
buena práctica es además cifrar el repositorio y acotar quién puede ver el
espacio de trabajo.

Después construye el mapa de configuración y un Pod que lo consume. Las
variables entran en masa desde el mapa, lo que permite promover un entorno
cambiando un objeto y no el manifiesto, y el mismo mapa se monta como archivo
dentro del contenedor, con la diferencia sutil de que el montaje aparece en
el sistema de archivos y las variables aparecen en el entorno del proceso.

La parte más interesante llega al final: actualizamos el mapa y esperamos.
El sistema no reinicia el contenedor; el kubelet sincroniza los volúmenes
periódicamente y el archivo nuevo aparece adentro, con un enlace simbólico
que se cambia de una sola vez para que la aplicación nunca lea un archivo a
medias. Esa es la recarga en caliente, y es lo que permite cambiar
configuración sin caída del servicio.

## 3. Verificación y cierre

Las verificaciones confirman que las variables llegaron al proceso, que el
archivo está montado y que la actualización se reflejó adentro del
contenedor sin reinicio. La limpieza borra el namespace, que se lleva
consigo el mapa, el secreto y el Pod; los objetos de configuración no dejan
residuos fuera del espacio de trabajo. En el próximo laboratorio vemos cómo
validar manifiestos antes de tocar el clúster: simulaciones y comparaciones.
