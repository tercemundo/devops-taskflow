# Guion — `02_lab_sondas_probes_y_recursos` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio dos: las tres sondas de Kubernetes. El objetivo es demostrar en
vivo qué le pasa a un Pod en cada caso: una aplicación de arranque lento que
necesita margen, una que deja de responder y debe salir del Service sin
reiniciarse, y una que se queda colgada y hay que reiniciar. Cada sonda
resuelve un problema distinto y confundirlas es el error más común.

## 2. La solución paso a paso

La solución aplica el manifiesto y observa el arranque protegido por la
sonda de inicio, que le da tiempo suficiente antes de rendirse: mientras esa
sonda siga dando vueltas, las otras dos no se evalúan, y eso es exactamente
lo que evita que una base lenta sea matada al arrancar.

Después viene la demostración de la sonda de disponibilidad. Sacamos el Pod
del Service y vemos dos cosas importantes: el Pod sigue vivo, con el mismo
identificador y sin ningún reinicio, y el tráfico se mueve al otro Pod en
segundos. Esa es la diferencia clave con la sonda de vida: una saca al Pod
de la rotación, la otra lo mata. La disponibilidad protege a los usuarios;
la vida protege al proceso.

Recuperamos la disponibilidad y el Pod vuelve a recibir tráfico, otra vez
sin reiniciarse. Para cerrar provocamos el bloqueo en el segundo Pod: la
aplicación queda colgada, la sonda de vida deja de responder y el contenedor
se reinicia, con el contador de reinicios subiendo y el estado guardado del
intento anterior disponible para diagnóstico.

## 3. Verificación y cierre

Las verificaciones confirman que las tres sondas actuaron como corresponde:
la sonda de inicio dio margen de arranque, la de disponibilidad movió el
tráfico sin tocar el contenedor, y la de vida reinició el bloqueado. La
limpieza borra el namespace y todos sus objetos: Pods, servicios y las
definiciones de las sondas. En el próximo laboratorio vemos configuración:
secretos, mapas de configuración y volúmenes.
