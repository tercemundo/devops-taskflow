# Guion — `09_lab_requests_limits_y_qos` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio seis: recursos y clases de calidad de servicio. El objetivo es
ver cómo se pide y se limita CPU y memoria, y qué le pasa al Pod según lo
que pida: algunos tienen garantía absoluta, otros corren mientras haya y
otros van al final de la cola. También se ve la consecuencia de pasarse del
límite de memoria.

## 2. La solución paso a paso

La solución crea un namespace con un Pod para cada una de las tres clases
de calidad de servicio, y revisa en cada caso los pedidos, los límites y la
clase que les asignó el sistema. La regla es simple de recordar: si pedís
límites en los dos recursos, tenés garantía; si pedís en uno solo, sos
elástico; y si no pedís nada, vas al final de la cola cuando el nodo se
llena.

Después sube el límite de memoria de un Pod por debajo de lo que consume y
lo empuja hasta la terminación, mostrando el motivo de la muerte por exceso
de memoria.

## 3. Verificación y cierre

Las verificaciones confirman que los tres Pods tienen la clase esperada y
que el que se pasó del límite terminó por ese motivo. El detalle del estado
merece atención: el motivo de la terminación dice exceso de memoria, el
código de salida es el ciento treinta y siete y el contador de reinicios
está en cero, porque la política de reinicio era nunca: el sistema dejó el
cadáver para que lo diagnostiquemos en lugar de reincarlo en bucle. Y acá
está la diferencia central del laboratorio: cuando se pasa la memoria, el
sistema mata al proceso; cuando se pasa la CPU, no mata a nadie, sólo lo
frena, porque la CPU se puede reponer y la memoria no. La limpieza borra el
namespace con sus tres Pods. En el próximo laboratorio vemos afinidad de
nodos, distribución y drenado.
