# Guion — `09_stash_worktree_flujo_paralelo` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio nueve: flujo paralelo sin perder trabajo. El objetivo es
resolver la situación más común del día a día: hay trabajo sin commitear en
la rama principal y te piden arreglar un bug urgentemente. El escenario
deja exactamente eso, con cambios en curso y sin guardar.

## 2. La solución paso a paso

La solución guarda todo en un stash, incluyendo los archivos que git todavía
no rastrea, verifica que el árbol quede limpio, cambia a la rama principal,
arregla el bug y después recupera el trabajo guardado, que lo devuelve tal
cual estaba. Para terminar, abre un worktree, que es un segundo directorio
de trabajo apuntando al mismo repositorio, para preparar una rama de release
en paralelo sin tocar el árbol original.

## 3. Verificación y cierre

Las verificaciones revisan que el stash devolvió el trabajo sin conflictos y
que el worktree quedó listo con su rama. La limpieza borra stash, worktrees y
repositorio. En el próximo laboratorio vemos cómo llevar un commit puntual a
otra rama y cómo deshacer un cambio ya publicado.
