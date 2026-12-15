# Guion — `08_rescate_reflog_y_hooks` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio ocho: rescatar trabajo perdido y bloquear secretos. El objetivo
es vivir los dos problemas clásicos: alguien hizo un reinicio duro y se
llevó un commit con código, y un secreto estuvo a punto de entrar al
historial. El escenario simula el desastre: el archivo ya no existe y el
commit tampoco aparece en la rama.

## 2. La solución paso a paso

La solución encuentra el commit perdido mirando el registro de movimientos de
HEAD, lo recupera y verifica que el código vuelva. Después instala un hook
que se ejecuta antes de cada commit, lo prueba con un archivo de entorno y
con un secreto en texto plano, y confirma que ambos casos quedan bloqueados
mientras que un commit limpio pasa sin problemas.

## 3. Verificación y cierre

Las verificaciones confirman que el archivo rescatado existe de nuevo y que
el hook bloquea los secretos. La limpieza borra el repositorio y los hooks. En
el próximo laboratorio vemos el flujo paralelo: stash para guardar trabajo en
curso y worktree para trabajar en dos ramas a la vez.
