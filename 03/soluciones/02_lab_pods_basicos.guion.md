# Guion — `02_lab_pods_basicos` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio diez: el Pod por sí solo. El objetivo es entender qué es un Pod,
cómo se inspecciona y, sobre todo, la diferencia práctica con un Pod
detrás de un controlador: el suelto no se repara. El escenario deja un
namespace declarativo y un Pod de práctica.

## 2. La solución paso a paso

La solución crea el namespace y el Pod con una sola aplicación, aisla el
espacio de trabajo y lo inspecciona: el estado en la salida corta y el
detalle completo del objeto. Después levanta un segundo Pod para el
diagnóstico, borra el primero y muestra el punto clave: nadie lo reemplaza.
Para cerrar, contrasta con lo que pasaría detrás de un despliegue, que sí
tiene controlador.

## 3. Verificación y cierre

Las verificaciones confirman que el Pod quedó corriendo, que el aislamiento
por namespace funciona y que el borrado no fue reparado. Merece detenerse en
la evidencia: al borrar el Pod suelto, el objeto desaparece del listado y no
aparece ningún reemplazo, porque no hay ningún controlador mirando ese
espacio de trabajo; la identidad del Pod, su identificador único, se pierde
para siempre y el que vuelva a crearse será un objeto distinto. Detrás de un
despliegue en cambio, el controlador sí cuenta los Pods y recrea el que falta,
que es la razón práctica por la que casi nadie crea Pods sueltos en
producción. La limpieza borra el namespace con todo lo que contiene. En el
próximo laboratorio vemos las fases de vida de un Pod y sus políticas de
reinicio.
