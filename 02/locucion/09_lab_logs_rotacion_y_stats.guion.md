# Guion — `09_lab_logs_rotacion_y_stats` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio nueve: logs y métricas. Un contenedor ruidoso puede llenar el
disco con logs infinitos si nadie lo acota. El objetivo es configurar la
rotación acotada, leer los logs con filtros útiles y medir el consumo real
de cada contenedor, además de llevar el inventario de todo lo que corre.

## 2. La solución paso a paso

La solución levanta un contenedor que genera logs sin parar con la rotación
configurada, y comprueba que la limitación quedó aplicada sobre ese
contenedor. Después lee los filtrando por número de líneas y por texto, revisa
las métricas de tiempo real de cada uno y el consumo agregado del demonio.
Para cerrar hace la limpieza selectiva, el criterio que se usa en un host con
producción: borrar sólo lo que corresponde.

## 3. Verificación y cierre

Las verificaciones confirman que la rotación está activa, que los filtros
funcionan y que la limpieza no se llevó nada que debía quedarse. La limpieza
final retira los contenedores de práctica. Con esto cerramos el módulo de
Docker: persistencia, imágenes ligeras, redes, transporte, registro,
configuración, builds, salud y observabilidad.
