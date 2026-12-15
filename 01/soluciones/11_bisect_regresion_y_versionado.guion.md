# Guion — `11_bisect_regresion_y_versionado` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio once: regresiones y versionado. El objetivo es encontrar, sin
adivinar, el commit exacto que rompió los tests, y después etiquetar la
versión corregida siguiendo el versionado semántico. El escenario deja un
repositorio donde los tests fallan en el commit actual y nadie sabe desde
cuándo.

## 2. La solución paso a paso

La solución sale del bisect manual y usa el modo de búsqueda automática con
un script que corre los tests, así git avanza solo entre los commits buenos y
malos hasta apuntar al culpable. Después sale de ese modo, corrige el bug en
la rama principal, vuelve a correr los tests y cierra con un tag anotado que
marca la versión.

## 3. Verificación y cierre

Las verificaciones confirman que el commit culpable quedó identificado, que
los tests pasan de nuevo y que el tag anotado existe con su mensaje. La
limpieza borra el repositorio y los tags. En el último laboratorio del módulo
vemos el escenario más delicado: reescribir historia que ya está en un
remoto compartido.
