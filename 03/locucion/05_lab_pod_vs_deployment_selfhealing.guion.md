# Guion — `05_lab_pod_vs_deployment_selfhealing` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio trece: auto-reparación y jerarquía. El objetivo es ver con las
propias ojos la diferencia entre un Pod suelto y un Pod detrás de un
despliegue: quién lo reemplaza cuando muere, y de qué está hecho realmente
un despliegue por dentro. El escenario deja los dos casos lado a lado.

## 2. La solución paso a paso

La solución crea el namespace, un Pod suelto y un despliegue con tres
réplicas, y muestra la jerarquía completa: el despliegue no gestiona Pods
directamente, hay un conjunto de réplicas en el medio. Después mata el Pod
suelto y nadie lo reemplaza, y mata uno del despliegue y el controlador lo
recrea enseguida. Cierra escalando a cinco réplicas y observando que se
agregan sin inventar un controlador nuevo.

## 3. Verificación y cierre

Las verificaciones confirman que el suelto quedó muerto, que la réplica se
reparó sola y que el escalado funcionó. La limpieza borra el namespace. En
el próximo laboratorio vemos auto-escalado por carga con el HPA.
