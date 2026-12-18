MÓDULO 02 · DOCKER & COMPOSE

01_buscar_bajar_medir_imagen
Desafío · 01_buscar_bajar_medir_imagen

Objetivo
Resolver el ejercicio 01_buscar_bajar_medir_imagen del módulo 02. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-docker-01-imagen

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Buscar una imagen en Docker Hub
docker search alpine --limit 5

ColumnaQué muestra NAMENombre de la imagen DESCRIPTIONDescripción corta
STARSPopularidad (estrellas) OFFICIAL [OK] si es imagen oficial AUTOMATED [OK] si es build
automático
Tip: docker search consulta el índice público. Para búsquedas más ricas, usá la web
https://hub.docker.com.

Bajar (pull) la imagen
docker pull alpine:latest

Salida típica:
latest: Pulling from library/alpine
a1b2c3d4e5f6: Pull complete
Digest: sha256:...
Status: Downloaded newer image for alpine:latest
docker.io/library/alpine:latest

alpine:latest = repositorio:tag. Si omitís el tag, Docker asume :latest .

Cada línea xx: Pull complete es una capa (layer) descargada.
El Digest (sha256) identifica exactamente esa versión de la imagen.

Medir el tamaño
Formato legible (human-readable):
docker images alpine:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
# alpine:latest 7.8MB

Tamaño exacto en bytes (para scripts):
docker image inspect alpine:latest --format '{{.Size}}'
# 7812345

Ojo: docker images muestra el tamaño virtual (suma de capas únicas). Si tenés varias imágenes
que comparten capas, el espacio real en disco es menor.

Probar que funciona
docker run --rm alpine:latest echo "hola desde alpine"
# hola desde alpine

--rm = borra el contenedor al terminar (no queda basura).
alpine trae sh , echo , ls , cat , etc. (muy liviana: ~8 MB).

Comparar con busybox (opcional)
docker pull busybox:latest
docker images busybox:latest --format "{{.Repository}}:{{.Tag}} {{.Size}}"
# busybox:latest 1.2MB

busybox es aún más chica (~1 MB) pero tiene menos herramientas.

Verificaciones
#Qué compruebaCómo 1 docker search devuelve resultados docker search alpine --limit 1
2 docker pull descarga sin errorexit code 0 3Imagen aparece en docker images docker images
alpine:latest -q no vacío 4Tamaño > 0 docker image inspect alpine:latest --format '{{.Size}}'
> 0 5 docker run ejecuta comando docker run --rm alpine echo test imprime "test"

Errores frecuentes
1. Error response from daemon: pull access denied → La imagen no existe o es privada. Verificá el
nombre en Docker Hub. 2. manifest unknown → El tag no existe (p.ej. alpine:3.20 sí existe,
alpine:latest siempre existe). 3. Tamaño 0 en docker images → La imagen no se bajó bien;
volvé a hacer pull .

devops-taskflow · módulo 02 · 01_buscar_bajar_medir_imagen

