# Guion — `07_lab_nodes_affinity_y_drain` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio siete: dónde cae cada Pod y cómo se saca un nodo de servicio. El
objetivo es tres cosas: fijar un Pod a un nodo con etiquetas, distribuir
las réplicas en lugar de apilarlas, y drenar un nodo para mantenimiento sin
dejar trabajo colgado. El escenario tiene dos agentes etiquetados para el
ejercicio.

## 2. La solución paso a paso

La solución arranca con una verificación previa que no modifica nada, agrega
las etiquetas exclusivas del laboratorio y los despliegues. Después cambia el
pin de un nodo al otro y drena sólo los Pods del ejercicio, dejando intacto
lo demás. Verifica que las réplicas se recrearon en el nodo destino antes de
devolver el primero a servicio, y lo deja programable de nuevo.

## 3. Verificación y cierre

Las verificaciones confirman que la distribución se mantuvo, que el drenado
sólo tocó los Pods del lab y que ambos nodos quedaron sanos. La limpieza
quita las etiquetas y borra los despliegues. En el próximo laboratorio vemos
servicios y políticas de red.
