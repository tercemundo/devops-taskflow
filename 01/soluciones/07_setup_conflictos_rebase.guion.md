# Guion — `07_setup_conflictos_rebase` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio siete: conflictos de rebase resueltos a mano. El objetivo es
enfrentar un conflicto real al rebasear una rama de corrección sobre la
principal, resolverlo conservando toda la información de ambos lados y
después limpiar la historia con un rebase interactivo. El escenario deja dos
ramas que tocaron el mismo archivo de base de datos.

## 2. La solución paso a paso

La solución arranca el rebase que va a fallar a propósito, muestra el
conflicto y lo resuelve en el paso más delicado: conservar todos los
parámetros de ambos lados, sin sobreescribir ni descartar nada. Después entra
al rebase interactivo para eliminar un commit de trabajo intermedio que no
debería quedar en la historia, y revisa el historial final.

## 3. Verificación y cierre

Las verificaciones revisan que no se perdió ningún parámetro y que el commit
intermedio desapareció del historial. La limpieza borra el repositorio. En el
próximo laboratorio vemos el rescate: qué hacer cuando un reinicio duro se
llevó por delante un commit con código.
