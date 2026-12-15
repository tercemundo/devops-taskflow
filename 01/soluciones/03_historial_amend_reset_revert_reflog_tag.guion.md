# Guion — `03_historial_amend_reset_revert_reflog_tag` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio tres: corregir y rescatar historial. El objetivo es aprender a
arreglar lo que ya se commiteó sin romper nada: incorporar un archivo
olvidado, corregir un error en el mensaje, deshacer cambios y, sobre todo,
rescatar trabajo que se dio por perdido. El escenario deja un repositorio
corto con los errores típicos ya cometidos.

## 2. La solución paso a paso

La solución usa el amend para incorporar el archivo olvidado y arreglar el
mensaje, restore para limpiar el área de staging y el directorio de trabajo,
y los tres modos de reset sobre una rama de práctica para ver el efecto exacto
de cada uno. Después hace un revert, que deshace un commit sin reescribir la
historia, rescata un commit perdido mirando el registro de movimientos de
HEAD, y cierra con un tag anotado.

## 3. Verificación y cierre

Las verificaciones confirman que la historia quedó como corresponde y que el
commit rescatado volvió a existir. La limpieza borra el repositorio. En el
próximo laboratorio vemos las ramas: creación, merge, conflictos reales,
stash, rebase y cherry-pick.
