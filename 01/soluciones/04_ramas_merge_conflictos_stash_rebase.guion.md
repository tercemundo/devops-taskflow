# Guion — `04_ramas_merge_conflictos_stash_rebase` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio cuatro: ramas, merges y conflictos. El objetivo es entender
cuándo git avanza en línea recta, cuándo crea un punto de unión entre dos
historias y qué hacer cuando dos ramas tocaron exactamente lo mismo. El
escenario deja un repositorio con una rama de feature ya avanzada sobre la
principal y un conflicto real esperando en el archivo de rutas.

## 2. La solución paso a paso

La solución crea y renombra ramas, hace un avance rápido y después un merge
de tres vías, resuelve el conflicto en cuatro pasos conservando lo bueno de
ambos lados, guarda trabajo en curso con stash, linealiza la historia con
rebase y lleva un commit puntual con cherry-pick. Para terminar, integra las
ramas ya trabajadas y limpia las que sobran.

## 3. Verificación y cierre

Las verificaciones revisan que el conflicto quedó resuelto sin perder
cambios, que el stash devolvió el trabajo tal cual estaba y que la historia
quedó lineal. La limpieza borra el repositorio. En el próximo laboratorio
salimos de lo local: conectamos el repo con el Gitea del curso y publicamos
por primera vez.
