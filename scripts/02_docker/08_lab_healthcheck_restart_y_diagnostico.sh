#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-health"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app"
cd "$WORK_DIR"

cat << 'EOF' > app/Dockerfile
FROM python:3.12-slim
LABEL tf.lab.ejercicio="08-healthcheck-restart"
WORKDIR /app
COPY server.py /app/server.py
EXPOSE 8000
# El healthcheck también puede vivir en la imagen (las flags -CLI lo pisan)
HEALTHCHECK --interval=5s --timeout=3s --start-period=10s --retries=3 \
  CMD python3 -c "import urllib.request,sys; urllib.request.urlopen('http://localhost:8000/health', timeout=2); sys.exit(0)" || exit 1
CMD ["python3", "/app/server.py"]
EOF

cat << 'EOF' > app/server.py
from http.server import BaseHTTPRequestHandler, HTTPServer
import json, os, sys

class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/health":
            # /tmp/unhealthy -> la sonda devuelve 503 (simula dependencia caida)
            code = 503 if os.path.exists("/tmp/unhealthy") else 200
            body = json.dumps({"status": "degraded" if code != 200 else "ok"}).encode()
        else:
            code, body = 200, b'{"service":"tf-lab-web"}'
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        sys.stdout.write("[http] %s\n" % (fmt % args))
        sys.stdout.flush()

HTTPServer(("0.0.0.0", 8000), H).serve_forever()
EOF

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (HEALTHCHECK, politica de reinicio y diagnostico):"
echo "1. Construye la imagen (el HEALTHCHECK ya viene declarado en el Dockerfile):"
echo "   docker build -t tf-lab-web:1.0 -f app/Dockerfile app"
echo "2. Levántala con política de reinicio:"
echo "   docker run -d --name tf-lab-web \\"
echo "     --restart unless-stopped \\"
echo "     -p 18090:8000 \\"
echo "     tf-lab-web:1.0"
echo "   # Variante equivalente SIN healthcheck en la imagen (flags en línea):"
echo "   docker run -d --name tf-lab-cli --restart unless-stopped -p 18091:8000 \\"
echo "     --health-cmd='python3 -c \"import urllib.request;urllib.request.urlopen(\\\"http://localhost:8000/health\\\")\"' \\"
echo "     --health-interval=5s --health-timeout=3s --health-retries=3 --health-start-period=10s \\"
echo "     python:3.12-slim sh -c 'python3 -m http.server 8000 & sleep infinity'"
echo "   # (las flags -CLI tienen prioridad sobre el HEALTHCHECK de la imagen)"
echo "2. Observá el estado pasar de (health: starting) a (healthy):"
echo "   watch -n1 'docker ps --format \"table {{.Names}}\\t{{.Status}}\"'   # Ctrl+C para salir"
echo "   docker inspect --format '{{json .State.Health}}' tf-lab-web | python3 -m json.tool"
echo "   docker inspect --format '{{.State.Health.Status}} tras {{.RestartCount}} reinicios'"
echo "3. Simulá una dependencia caída (NO reinicia el contenedor, sólo lo pone unhealthy):"
echo "   docker exec tf-lab-web touch /tmp/unhealthy"
echo "   sleep 20 && docker inspect --format '{{.State.Health.Status}}' tf-lab-web   # unhealthy"
echo "   curl -s -o /dev/null -w '%{http_code}\n' http://localhost:18090/health        # 503"
echo "   docker exec tf-lab-web rm -f /tmp/unhealthy   # se recupera solo"
echo "4. Simulá una app que CRASHEA: mirá la política de reinicio en acción:"
echo "   # OJO: no podés matar al PID 1 desde adentro (el kernel ignora SIGKILL/SIGTERM"
echo "   # que no tengan manejador dentro del namespace) ni con 'docker kill' (eso cuenta"
echo "   # como parada manual y la política NO actúa). La forma realista es que la APP"
echo "   # termine con error => un contenedor crash-loop:"
echo "   docker run -d --name tf-lab-crash --restart=on-failure:5 alpine:3.20 sh -c 'exit 1'"
echo "   sleep 15"
echo "   docker inspect --format 'reintentos={{.RestartCount}} estado={{.State.Status}} exit={{.State.ExitCode}}' tf-lab-crash"
echo "   # RestartCount sube 0..5 y el contenedor queda 'exceeded' (límite de on-failure:5)"
echo "   # Probá también con 'always' o 'unless-stopped' y compará:"
echo "   docker update --restart=always tf-lab-crash    # se puede cambiar en caliente"
echo "   docker start tf-lab-crash && sleep 10 && docker inspect --format 'reintentos={{.RestartCount}}' tf-lab-crash"
echo "   docker update --restart=no tf-lab-crash && docker rm -f tf-lab-crash"
echo "5. Diagnóstico en vivo:"
echo "   docker ps -a --filter name=tf-lab-web"
echo "   docker logs --tail 20 --timestamps tf-lab-web"
echo "   docker top tf-lab-web"
echo "   timeout 5 docker events --filter container=tf-lab-web --since 10m   # Ctrl+C"
echo "   docker stats --no-stream"
echo "6. Políticas de reinicio (elegí según el caso):"
echo "   no (default) | always | unless-stopped | on-failure[:max-reintentos]"
echo "   docker update --restart=on-failure:5 tf-lab-web    # se puede cambiar en caliente"
echo "================================================================="
