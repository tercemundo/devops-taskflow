# Guion — `01_lab_pods_deployments_estrategias` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Primer laboratorio de Kubernetes: Pods, Deployments y estrategias de
despliegue. El objetivo es ver cómo se inspecciona un Pod, qué mira el
controlador antes de actualizar una versión y qué hacer cuando un despliegue
sale mal. El escenario deja un namespace de práctica con un Deployment de
nginx en su primera versión.

## 2. La solución paso a paso

La solución crea el namespace y el Deployment en la versión uno, inspecciona
el Pod y lee la estrategia de actualización que está configurada. Después
actualiza la imagen para disparar el Rolling Update, provoca un despliegue
roto, lo diagnostica y hace el rollback. Cierra con un despliegue canary:
una fracción de las réplicas en la versión nueva detrás de un Service común.

## 3. Verificación y cierre

Las verificaciones confirman que el Rolling Update avanzó, que el rollback
restauró la versión buena y que el canary quedó con la proporción pedida.
La limpieza borra el namespace. En el próximo laboratorio vemos las sondas:
startup, readiness y liveness, y los recursos que le pedimos al Pod.
