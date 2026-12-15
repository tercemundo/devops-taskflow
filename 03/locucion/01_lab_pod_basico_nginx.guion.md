# Guion — `01_lab_pod_basico_nginx` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Primer laboratorio de Kubernetes: qué es un Pod y cómo se crea uno simple.
El objetivo es entender la unidad mínima de despliegue: un Pod que corre
nginx, cómo se inspecciona y, sobre todo, qué pasa cuando se borra sin tener
un controlador detrás. El escenario deja un namespace aislado y un manifiesto
listo para aplicar.

## 2. La solución paso a paso

La solución crea el namespace y el Pod con un solo apply, espera a que el
contenedor nginx esté listo y muestra cómo inspeccionarlo: salida corta,
detalle completo del objeto y logs del contenedor. Después entra al
contenedor con exec para confirmar que nginx responde. Para cerrar, borra el
Pod y verifica que nadie lo recrea: no hay Deployment, no hay ReplicaSet, el
Pod simplemente desaparece.

## 3. Verificación y cierre

Las verificaciones confirman que el namespace existe, que el Pod quedó
Running, que los logs son accesibles y que tras el borrado no queda ningún
Pod en el namespace. La limpieza elimina el namespace completo. En el próximo
laboratorio vemos un Pod suelto con más detalle: aislamiento por namespace,
inspección profunda y mortalidad frente a un Deployment.
