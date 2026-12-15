# Guion — `14_lab_statefulset_identidad_y_dns` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio quince: identidad estable en estado conjunto. El objetivo es
entender por qué las réplicas de un estado conjunto no son intercambiables:
cada una tiene nombre propio, su propio volumen y su propia dirección dentro
del clúster. El escenario deja un servicio sin balanceo y un conjunto de
tres réplicas.

## 2. La solución paso a paso

La solución crea el namespace, el servicio sin balanceo y el conjunto de
estado, y revisa la identidad: nombres ordinales y un reclamo de volumen por
réplica. Los ordinales no son decorativos: ordenan el arranque, ordenan el
apagado y dan a cada réplica un nombre fijo que el resto del sistema puede
usar sin riesgo de que mañana signifique otra cosa.

Después abre un Pod cliente y resuelve el nombre de cada réplica por
separado desde dentro del clúster. Ese nombre funciona porque detrás está
el servicio sin balanceo, que registra la dirección de cada Pod; la
combinación de conjunto de estado y servicio sin balanceo es la que hace
posible que una base de datos sea alcanzable por un nombre estable, y es
el patrón sobre el que se montan casi todos los sistemas con estado.

Borramos la réplica del medio y esperamos: vuelve con el mismo nombre y el
mismo volumen, aunque con otro identificador interno. Ese detalle es la
prueba de la identidad: el objeto es nuevo, pero el rol y el almacenamiento
son los mismos. Cierra escalando a cinco y volviendo a tres, mostrando que
el borrado es en orden inverso, primero las réplicas de mayor número, que
es la única forma segura de reducir un estado conjunto sin perder datos.

## 3. Verificación y cierre

Las verificaciones confirman que el nombre de cada réplica resuelve por
separado, que el volumen se mantuvo tras el borrado y que la reducción se
produjo en orden inverso. La limpieza borra el namespace, el conjunto y los
reclamos de almacenamiento. En el último laboratorio vemos el conjunto de
demonios: un agente por cada nodo.
