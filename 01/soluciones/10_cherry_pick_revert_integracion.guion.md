# Guion — `10_cherry_pick_revert_integracion` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio diez: integrar selectivamente y deshacer en público. El objetivo
es dos técnicas opuestas: llevar a la rama principal sólo el commit que
interesa de una rama de corrección, y deshacer un cambio que ya se publicó
sin reescribir la historia. El escenario deja una rama con dos commits, uno
de código y otro de documentación, y un commit con una credencial.

## 2. La solución paso a paso

La solución hace la selección del commit de fix únicamente y comprueba que el
commit de documentación no se coló. Después usa el revert sobre el commit con
la credencial, que agrega un commit nuevo que revierte el cambio en lugar de
resetear la historia. Y verifica el punto clave: el token sigue existiendo en
el historial, pero ya no está en el árbol de archivos actual.

## 3. Verificación y cierre

Las verificaciones confirman que sólo pasó el commit pedido y que la
credencial salió del árbol sin reescribir nada. La limpieza borra los
repositorios. En el próximo laboratorio vemos regresiones: encontrar con
bisect el commit culpable y etiquetar versiones.
