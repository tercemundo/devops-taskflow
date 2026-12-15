# Guion — `05_gitea_local_despliegue_y_remote` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio cinco: el remoto con Gitea local. El objetivo es publicar el
repositorio en el servidor Gitea del curso y simular el flujo diario entre
dos desarrolladores. El escenario deja el proyecto local con su primer
commit, una clave SSH generada y las credenciales disponibles en tiempo de
ejecución, sin escribirlas nunca en el historial.

## 2. La solución paso a paso

La solución verifica que el stack esté vivo, se autentica por API y registra
la clave SSH, conecta el remoto principal y publica el primer commit. Después
clona el repositorio hacia otro directorio, como si fuera un segundo
desarrollador, y practica el intercambio diario: publicar, traer, mergear y
leer cuánto adelante o atrás está cada clon. Publica un tag, limpia
referencias huérfanas y verifica que todo el tráfico también funcione por
SSH.

## 3. Verificación y cierre

Las verificaciones confirman que los dos clones están sincronizados y que el
tráfico funciona con token y con clave. La limpieza borra los directorios
locales y retira el repositorio y la clave del servidor. En el próximo
laboratorio agregamos integración continua: protección de la rama principal,
pull request y acciones en verde.
