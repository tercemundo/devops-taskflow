# Guion — `16_lab_daemonset_agente_por_nodo` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio dieciséis: un agente por cada nodo. El objetivo es ver cómo un
conjunto de demonios garantiza exactamente un Pod por nodo, cómo conoce el
nombre de su nodo y cómo deja evidencia en el archivo del sistema. Es el
patrón de los agentes de monitoreo, recolección y red.

## 2. La solución paso a paso

La solución cuenta los nodos del clúster como referencia, aplica el conjunto
de demonios y espera su Pod en cada nodo. Verifica que sea exactamente uno
por nodo y mira la API descendente: el nombre del nodo y la dirección del
anfitrión llegan como variables dentro del contenedor. Después comprueba el
archivo montado desde el host, con el mismo contenido en el Pod y en el
nodo, y etiqueta un nodo para demostrar que la cobertura no cambia.

## 3. Verificación y cierre

Las verificaciones confirman la cobertura por nodo, las variables de la API
descendente y el archivo compartido. La limpieza borra el conjunto y deja el
archivo como evidencia. Con esto cerramos el módulo de Kubernetes: desde el
Pod básico hasta los controladores de estado y los agentes por nodo.
