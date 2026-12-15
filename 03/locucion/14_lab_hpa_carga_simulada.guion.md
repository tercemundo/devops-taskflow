# Guion — `14_lab_hpa_carga_simulada` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio catorce: auto-escalado horizontal. El objetivo es montar un
escalador que mida la carga real de CPU y agregue réplicas cuando la gente
llega, y verlo escalar de verdad con una carga simulada. El escenario deja
el servidor de métricas del clúster listo para medir.

## 2. La solución paso a paso

La solución verifica primero que las métricas del clúster estén disponibles.
Sin ese servidor no hay auto-escalado posible: el escalador es ciego sin
mediciones, y por eso la primera comprobación es que las métricas fluyan.

Después crea el despliegue, el servicio y el escalador con su mínimo, su
máximo y el objetivo de carga, y espera la primera medición. Este período
inicial es deliberado: el escalador necesita dos mediciones consecutivas
antes de decidir, y mientras tanto las réplicas se quedan en el mínimo.

Luego dispara una ráfaga de peticiones contra el servicio durante unos
segundos y observamos el trabajo en curso. El generador de carga consume CPU
de verdad en cada réplica, y el servidor de métricas la muestrea
periódicamente; cuando el promedio supera el objetivo, el escalador calcula
cuántas réplicas faltan y pide el aumento. En este caso el cálculo es
directo: con el objetivo a la mitad de la carga, duplicar es lo esperado, y
el techo de cinco réplicas evita que una ráfaga inesperada dispare la cuenta
sin límite.

Las réplicas nuevas tardan un poco en estar: hay que agendarlas, bajar la
imagen si hace falta y esperar que la sonda de disponibilidad las dé por
buenas; recién entonces entran a repartir carga. Por eso el escalador no
reacciona al instante, y por eso también no vuelve a bajar apenas termina la
ráfaga. La bajada tiene su período de calma: el escalador espera varios
minutos de mediciones bajas antes de quitar réplicas, porque subir y bajar
en bucle, ese temblor que llaman oscilación, es peor que quedarse un poco
de más. En el estado final veremos las réplicas nuevas con su medición
reciente y el escalador esperando la ventana de reducción.

## 3. Verificación y cierre

Las verificaciones confirman que el escalador midió CPU, que subió con la
carga, que respetó su techo y que quedó dentro de los límites configurados.
La limpieza borra el namespace con el despliegue, el servicio y el
escalador. En el próximo laboratorio volvemos a los estado conjuntos con
identidad y resolución de nombres.
