# Guion — `12_lab_viaje_del_pod_events_y_logs` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio doce: el viaje de un Pod y cómo se cuenta en eventos. El
objetivo es seguir la secuencia completa, desde que el scheduler lo asigna
hasta que el contenedor arranca, y usar esa historia para diagnosticar. El
escenario incluye un Pod con una imagen mal escrita, a propósito.

## 2. La solución paso a paso

La solución despliega el Pod pidiendo la imagen cada vez y observa el viaje:
agendado, descargando, descargado, creado, arrancado. Después lee los
eventos, que cuentan la historia completa en orden, y el detalle del objeto,
que junta la especificación y el estado en un solo lugar. Viene el
diagnóstico: la imagen inexistente deja el Pod esperando, y la corrección
del nombre con la actualización en caliente lo deja funcionando.

## 3. Verificación y cierre

Las verificaciones confirman que los eventos reflejan cada etapa, que el
fallo de imagen se diagnosticó y que la corrección dejó el Pod sano. La
limpieza borra el namespace. En el próximo laboratorio comparamos el Pod
suelto contra el despliegue y su auto-reparación.
