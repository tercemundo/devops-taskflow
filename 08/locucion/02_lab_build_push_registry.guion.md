## 1. Verificación de Dockerfiles y registry
El Lab 02 prepara en `/tmp/lab-app-build` el entorno de build. Verifica que existen los tres Dockerfiles multi-stage en el repo (backend-api, audit-worker, frontend) y que el registry local en `127.0.0.1:5000` responde. Copia los Dockerfiles para inspección y escribe `build-push.sh` que construye y publica con tag por SHA del commit, nunca `latest`, garantizando inmutabilidad.

## 2. Build y push con tag inmutable
El script `build-push.sh` usa el SHA corto del repo como tag (`8fca8e7` en la ejecución), construye las tres imágenes aprovechando la caché de capas Docker, y hace push al registry. `inspect.sh` muestra luego el digest real de cada imagen (la identidad inmutable), su tamaño y capas. En la corrida: taskflow-api 75 MB, taskflow-audit 63 MB, taskflow-web 20 MB, cada una con su digest SHA256 único.

## 3. Validación completa
La respuesta verifica que el registry conoce los tags, consulta los manifests por API para confirmar los digests, hace un pull real de una imagen para probar que containerd puede bajarla, y arranca un contenedor efímero validando que responde `/health/live`. El principio clave: en Kubernetes las imágenes se referencian por digest o tag inmutable, nunca por `latest`.