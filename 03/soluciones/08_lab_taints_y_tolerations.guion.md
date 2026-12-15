# Guion — `08_lab_taints_y_tolerations` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio cinco: taints y toleraciones. El objetivo es entender la
diferencia entre decirle a un nodo qué Pods acepta y decirle a un Pod dónde
tolera estar. Son las dos mitades del mismo mecanismo, y el escenario deja
varios agentes para practicar sin tocar el nodo de control.

## 2. La solución paso a paso

La solución verifica cuántos agentes hay y elige uno solo como objetivo,
aplica dos despliegues mientras todavía no hay restricción y comprueba que
todos los Pods corren. Después marca el nodo elegido con la restricción que
impide nuevos agendamientos, y muestra que los Pods ya corriendo no se
expulsan. Recién al borrarlos y forzar el reagendamiento se ven los efectos,
y al quitar la marca sólo vuelve el que esperaba ese permiso.

## 3. Verificación y cierre

Las verificaciones confirman que la marca no sacó Pods en marcha, que el
reagendamiento respetó la restricción y que la toleración hizo vuelta. La
limpieza devuelve el nodo a su estado original. En el próximo laboratorio
vemos requests, límites y las clases de calidad de servicio.
