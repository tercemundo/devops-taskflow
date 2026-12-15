# Guion — `06_integracion_pr_proteccion_y_actions` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio seis: integración continua con Gitea Actions. El objetivo es
montar el flujo completo: un workflow de integración corriendo en el runner
local, la rama principal protegida contra pushes directos, y el camino
obligatorio por rama y pull request. El escenario parte del repositorio ya
publicado en el laboratorio anterior.

## 2. La solución paso a paso

La solución confirma que el stack y el runner estén vivos, publica la rama
principal y vemos nacer el primer run de integración continua. Después
protege la rama principal por API, de modo que el push directo se rechaza,
crea una rama de feature, abre un pull request, lo mergea y mira el run
posterior junto con el historial de ejecuciones.

## 3. Verificación y cierre

Las verificaciones confirman que el push directo fue rechazado, que el pull
request se mergeó y que las ejecuciones quedaron en verde. La limpieza
retira los artefactos creados en el servidor. Con esto cierra la primera
parte del módulo; a partir del laboratorio siguiente vienen los ejercicios de
maestría, empezando por resolver conflictos de verdad con rebase.
