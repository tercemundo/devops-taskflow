#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-registry"
REGISTRY_PORT=5000

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app"
cd "$WORK_DIR"

cat << 'EOF' > app/Dockerfile
FROM python:3.12-slim
LABEL tf.lab.ejercicio="05-registry"
WORKDIR /app
COPY server.py /app/server.py
EXPOSE 8000
CMD ["python3", "/app/server.py"]
EOF

cat << 'EOF' > app/server.py
from http.server import BaseHTTPRequestHandler, HTTPServer
import json, sys

class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = json.dumps({"service": "tf-lab-api", "status": "ok", "path": self.path}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        sys.stdout.write("%s - %s\n" % (self.address_string(), fmt % args))
        sys.stdout.flush()

HTTPServer(("0.0.0.0", 8000), H).serve_forever()
EOF

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Registro Docker privado local + push/pull de imagen propia):"
echo "0. No hay daemon corriendo? Verificá con: docker info"
echo "1. Levanta un registro privado (imagen oficial registry:2) en el puerto $REGISTRY_PORT:"
echo "   docker volume create tf-lab-registry-data"
echo "   docker run -d --name tf-lab-registry \\"
echo "     -p $REGISTRY_PORT:$REGISTRY_PORT \\"
echo "     -v tf-lab-registry-data:/var/lib/registry \\"
echo "     registry:2"
echo "   # Alternativa 'instalada' en Debian (sin contenedor): sudo apt install docker-registry"
echo "2. Verificá la API del registro (debe responder vacío):"
echo "   curl -s http://localhost:$REGISTRY_PORT/v2/_catalog ; echo"
echo "   # {\"repositories\":[]}"
echo "3. Construye la imagen y subila con el prefijo del registro:"
echo "   docker build -t tf-lab-api:1.0 -f app/Dockerfile app"
echo "   docker tag tf-lab-api:1.0 localhost:$REGISTRY_PORT/tf-lab-api:v1"
echo "   docker push localhost:$REGISTRY_PORT/tf-lab-api:v1"
echo "4. Consultá el catálogo y las etiquetas:"
echo "   curl -s http://localhost:$REGISTRY_PORT/v2/_catalog ; echo"
echo "   curl -s http://localhost:$REGISTRY_PORT/v2/tf-lab-api/tags/list ; echo"
echo "5. Simulá 'perder' la imagen en local y recuperarla con pull:"
echo "   docker rmi tf-lab-api:1.0 localhost:$REGISTRY_PORT/tf-lab-api:v1"
echo "   docker images | grep tf-lab-api || echo 'ya no hay rastro local'"
echo "   docker pull localhost:$REGISTRY_PORT/tf-lab-api:v1"
echo "   docker run -d --name tf-lab-api-run -p 18080:8000 localhost:$REGISTRY_PORT/tf-lab-api:v1 &"
echo "   curl -s http://localhost:18080/ ; echo"
echo "   # (puerto 18080 elegido a propósito: 8080/8090/5000 pueden estar en uso en la máquina)"
echo "6. Verificá el digest (identificador inmutable del contenido):"
echo "   docker images --digests | grep tf-lab-api"
echo "   docker inspect --format '{{index .RepoDigests 0}}' localhost:$REGISTRY_PORT/tf-lab-api:v1"
echo "7. NOTA de seguridad/infra:"
echo "   - Con HTTP (sin TLS) Docker acepta localhost/127.0.0.0/8 sin configurar nada."
echo "   - Para un registro remoto por HTTP hay que agregarlo en"
echo "     /etc/docker/daemon.json -> \"insecure-registries\": [\"registry.miempresa.local\"]"
echo "     y reiniciar el daemon (sudo systemctl restart docker)."
echo "   - En producción: TLS con certificados, auth (token o htpasswd) y borrado de tags viejos."
echo "================================================================="
