#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Lab 05: docker cp a Apache para poner "Hola Mundo"
# Módulo: 02 (Docker & Compose) · Inicial · Fundamentos
#
# Deja armado:
#   - Imagen httpd:2.4 (Apache) descargada
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-docker-05-cp-apache"
mkdir -p "$WORK_DIR"

docker pull httpd:2.4 >/dev/null 2>&1

cat << 'EOF'
=================================================================
ESCENARIO LISTO EN: $WORK_DIR

La imagen httpd:2.4 (Apache) YA ESTÁ DESCARGADA.

CONSIGNA:
1. Corré un contenedor Apache en segundo plano:
      docker run -d --name mi-apache -p 8080:80 httpd:2.4

2. Verificá que sirve la página por defecto:
      curl -s http://localhost:8080 | head -5
      # Verás el "It works!" de Apache

3. **Creá tu propio index.html local** con "Hola Mundo":
      echo '<html><body><h1>Hola Mundo desde Docker cp</h1></body></html>' > /tmp/hola.html

4. **Copiá el archivo al contenedor** con docker cp:
      docker cp /tmp/hola.html mi-apache:/usr/local/apache2/htdocs/index.html

   Esto SOBREESCRIBE el index.html original dentro del contenedor corriendo.

5. Verificá que ahora dice "Hola Mundo":
      curl -s http://localhost:8080
      # Debe mostrar tu HTML con "Hola Mundo desde Docker cp"

6. (Alternativa) Hacé lo mismo pero creando el archivo DENTRO del contenedor:
      docker exec mi-apache sh -c 'echo "<h1>Otra forma</h1>" > /usr/local/apache2/htdocs/index.html'
      curl -s http://localhost:8080

7. Detené y borrá el contenedor:
      docker rm -f mi-apache

8. **Bonus: hacé una imagen permanente** con tu página (commit):
      docker run -d --name mi-apache2 -p 8081:80 httpd:2.4
      docker cp /tmp/hola.html mi-apache2:/usr/local/apache2/htdocs/index.html
      docker commit mi-apache2 mi-usuario/mi-apache:hola
      docker rm -f mi-apache2

      # Probá la imagen nueva:
      docker run -d --name test-apache -p 8082:80 mi-usuario/mi-apache:hola
      curl -s http://localhost:8082
      docker rm -f test-apache
      docker rmi mi-usuario/mi-apache:hola

=================================================================
EOF
