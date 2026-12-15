# Guion — `12_remoto_rebase_y_force_with_lease` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio doce: historia compartida y publicación segura. El objetivo es
entender qué pasa cuando dos personas trabajan sobre el mismo remoto y por
qué no se debe usar la fuerza simple. El escenario deja dos clonaciones del
mismo repositorio, una en cada directorio, como dos desarrolladores en
paralelo.

## 2. La solución paso a paso

La solución mira cómo está cada clon respecto del remoto, hace un commit
local y ve cómo la publicación se rechaza por no ser de avance rápido. Después
integra con un merge que preserva la historia, resuelve el conflicto que
aparece y por último reescribe la historia local usando la versión segura de
la fuerza, que sólo actúa si nadie más tocó el remoto desde la última vez que
lo vimos.

## 3. Verificación y cierre

Las verificaciones revisan que ambos clones queden alineados y que la historia
final sea lineal. La limpieza borra los clonados. Con esto cerramos el módulo
de git: ya tenés el ciclo local, las ramas, el remoto, la integración
continua y las herramientas de rescate.
