## 1. Capa de exposición con Traefik
El Lab 04 toma el stack base ya desplegado y agrega Ingress. Copia `ingress.yaml` del repo para el frontend (host `taskflow.local`, path `/` al Service frontend:8080). El frontend sirve la SPA y hace proxy de `/api/` al backend. Escribe un segundo Ingress `ingress-audit.yaml` que enruta `/audit/` al audit-worker:8001 usando un Middleware Traefik `stripPrefix` para quitar el prefijo `/audit` antes de llegar al microservicio.

## 2. Aplicación y descubrimiento del puerto
`expose.sh` aplica ambos Ingress y descubre el puerto del host donde Traefik publica (k3d mapea el port 80 del serverlb a un puerto alto en `127.0.0.1`, típicamente 18082). Muestra las URLs de prueba con header `Host: taskflow.local` para no tocar `/etc/hosts`.

## 3. Validación de enrutado dual
La respuesta verifica: ambos Ingress existen con `ingressClassName=traefik`, el Middleware `strip-audit` está configurado, la ruta `/` sirve la SPA (text/html), `/api/tasks` crea y lista tareas via frontend→backend, `/audit/health/live` responde del audit-worker demostrando que `stripPrefix` funcionó, y un host desconocido da 404. El evento de la tarea creada llega al audit-worker. Demostración completa: un host, dos microservicios, enrutado por path.