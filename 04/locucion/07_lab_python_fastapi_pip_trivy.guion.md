# Guion — `07_lab_python_fastapi_pip_trivy` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio siete: Python moderno con FastAPI, gestor de paquetes pip,
testing con pytest, documentación automática Swagger y escaneo de
vulnerabilidades con Trivy. El objetivo es ver el ciclo completo de
integración continua para una API Python: dependencias en requirements.txt,
tests unitarios, build multi-stage, análisis de seguridad y publicación
en registry local. La API es una calculadora simple de sumas y restas con
documentación OpenAPI automática.

## 2. La solución paso a paso

La solución empieza instalando las dependencias del requirements.txt y
ejecutando la suite de tests con pytest, que valida los endpoints de
suma, resta, healthcheck y el esquema OpenAPI. Después revisa el workflow
de Gitea Actions: usa builtin:checkout, corre pytest, construye la imagen
con Docker CLI en modo multi-stage (builder con dependencias, runtime
ligero sin herramientas de build), y ejecuta Trivy escaneando solo
vulnerabilidades HIGH y CRITICAL, fallando el build si las encuentra.
Luego hace un smoke test completo: levanta el contenedor, verifica
/healthz, los endpoints /suma y /resta, y confirma que Swagger/OpenAPI
está accesible en /docs y /openapi.json. Finalmente, en modo opt-in,
publica un tag único en el registry local y lo vuelve a descargar para
probar la imagen remota.

## 3. Verificación y cierre

Las verificaciones confirman que pytest pasa, el workflow tiene la
estructura correcta con builtin:checkout y Trivy, la imagen multi-stage
corre como usuario no root, el smoke test valida todos los endpoints y
la documentación Swagger, y Trivy no reporta vulnerabilidades críticas.
La limpieza elimina contenedor, imágenes locales y el directorio de
trabajo; en modo live borra solo el tag exacto publicado en el registry.
En el próximo laboratorio vemos el mismo patrón con Node.js y npm.
