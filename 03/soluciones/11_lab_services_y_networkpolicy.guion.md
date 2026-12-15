# Guion — `11_lab_services_y_networkpolicy` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio ocho: exposición y control de tráfico. El objetivo es dos cosas
distintas: darle una dirección estable a un grupo de Pods, y decidir quién
puede hablar con ellos. El escenario deja una aplicación web y dos clientes,
uno que debe pasar y otro que debe quedar afuera.

## 2. La solución paso a paso

La solución levanta el namespace con la web y los dos clientes sin ninguna
política, y comprueba que antes de aplicar reglas ambos clientes llegan por
HTTP. Ese es el punto de partida de cualquier clúster: por defecto, todo el
tráfico interno circula libremente y nadie lo frena.

Después aplica la política que niega todo el tráfico entrante hacia la
aplicación, y vuelve a probar: nadie pasa. La regla es explícita en su
negación, y ese es precisamente el comportamiento del criterio por defecto
cuando se configura: sin una política que permita, todo queda afuera.

Cierra abriendo la excepción justa, sólo por el puerto web y sólo desde el
cliente permitido, apuntando con etiquetas en lugar de con direcciones, que
cambian cada vez que un Pod se recrea.

## 3. Verificación y cierre

Las verificaciones confirman que tras la negativa nadie conectó, que la
excepción dejó pasar al cliente bueno y que el otro sigue bloqueado. Vale
la pena repetir el criterio: la política se aplica por etiquetas sobre los
Pods destino, se lista el tráfico entrante que se autoriza y lo que no
aparece listado queda prohibido; el cliente denegado se queda esperando la
conexión hasta que se agota el tiempo, que es la señal típica de una política
de red cortando el paso. La limpieza borra el namespace con su tráfico. En
el próximo laboratorio vemos persistencia real con estado conjunto y
volúmenes.
