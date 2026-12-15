# Guion — `02_lab_multistage_optimizacion` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio dos: imágenes pesadas y cómo arreglarlas. El escenario parte de
un Dockerfile malo, del estilo que escribe todo el mundo al principio: una
imagen enorme, corriendo como root y con todos los compiladores incluidos
aunque la aplicación jamás los va a usar. El objetivo es entender por qué
pesa tanto y construir la versión correcta.

## 2. La solución paso a paso

La solución construye primero la imagen mala para ver su tamaño real, y
después escribe la versión buena con una construcción por etapas: una etapa
de compilación que descarta todo lo que no se necesita, y una etapa final
sólo con lo que la aplicación necesita para correr, ejecutada por un usuario
sin privilegios. Construye la optimizada, compara los tamaños y verifica que
realmente corre como usuario no root.

## 3. Verificación y cierre

Las verificaciones confirman que la imagen optimizada pesa una fracción de
la original, que no corre como root y que la API responde igual. La limpieza
borra las imágenes. En el próximo laboratorio vemos las redes: por qué dos
contenedores no se hablan al arrancar y cómo aislar la base de datos.
