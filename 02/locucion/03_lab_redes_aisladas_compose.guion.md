# Guion — `03_lab_redes_aisladas_compose` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio tres: redes y race conditions en Compose. El escenario deja un
archivo de composición roto: la API arranca al mismo tiempo que la base,
intenta conectarse antes de que esté lista y falla. Es el problema clásico
del primer arranque, y el aislamiento de la red es la otra mitad del tema.

## 2. La solución paso a paso

La solución diagnostica qué está mal en el archivo roto y escribe la versión
corregida, con una comprobación de salud en la base y la API esperando a que
ella esté sana antes de arrancar. Después levanta el proyecto y muestra el
orden real de la salida: la api se conectó después de que la base respondiera.
Por último, revisa el aislamiento: la base no publica puertos hacia afuera y
la red del backend es interna.

## 3. Verificación y cierre

Las verificaciones confirman que los servicios arrancaron en orden, que la
base no expone puertos y que la red interna existe. La limpieza baja el
proyecto. En el próximo laboratorio vemos cómo transportar imágenes entre
máquinas sin registry: save, load, export e import.
