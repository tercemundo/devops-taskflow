# Guion — `02_ciclo_local_staging_diff_gitignore` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio dos: el ciclo local de trabajo con git. El objetivo es
internalizar las tres áreas de trabajo, el repositorio, el área de staging y
el directorio de trabajo, y aprender a mover archivos entre ellas con
precisión. El escenario deja un repositorio con archivos variados, incluido
un secreto que nunca debería entrar al historial.

## 2. La solución paso a paso

La solución recorre los estados con la vista corta, configura el gitignore
para excluir el entorno, las dependencias y los artefactos de build, sin
comerse el archivo importante que sí queremos versionar. Después deshace un
staging heredado, hace commits atómicos con la convención de mensajes,
audita el historial y comprueba que el secreto jamás llegó a ningún commit.

## 3. Verificación y cierre

Las verificaciones revisan que el gitignore haga lo que debe, que el
historial esté limpio y que el secreto no aparezca en ningún commit. La
limpieza borra el repositorio de práctica. En el próximo laboratorio vemos
cómo corregir el historial ya escrito: amend, restore, los tres modos de
reset, revert, reflog y tags.
