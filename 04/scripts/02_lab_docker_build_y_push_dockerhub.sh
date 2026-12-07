#!/usr/bin/env bash
# ============================================================================
# LAB 02 — Docker build y push opt-in a Gitea Container Registry
# Conserva el nombre histórico del lab y escribe sólo /tmp/lab-cicd-dockerhub.
# No construye imágenes, no inicia contenedores, no hace login ni push.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-dockerhub"
EXPECTED_WORK_DIR="/tmp/lab-cicd-dockerhub"
OWNER="02_lab_docker_build_y_push_dockerhub"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" ]]; then
  [[ -d "$WORK_DIR" ]] || {
    echo "ERROR: WORK_DIR existe y no es un directorio: $WORK_DIR" >&2
    exit 1
  }
  actual_owner="$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)"
  [[ "$actual_owner" == "$OWNER" ]] || {
    echo "ERROR: $WORK_DIR no tiene la guarda de este lab; no se sobrescribe." >&2
    exit 1
  }
fi

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/tests" "$WORK_DIR/.gitea/workflows"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > app.py
#!/usr/bin/env python3
"""API HTTP mínima con biblioteca estándar y endpoints para smoke tests."""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def response_for(path):
    """Mantiene la lógica separada del socket para poder probarla con unittest."""
    route = path.split("?", 1)[0]
    if route == "/healthz":
        return 200, {"status": "ok"}
    if route == "/":
        return 200, {
            "service": "taskflow-cicd",
            "message": "build local; push solamente opt-in",
        }
    return 404, {"error": "ruta no encontrada"}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, _format, *_args):
        return

    def do_GET(self):
        status, body = response_for(self.path)
        payload = json.dumps(body, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


class Server(ThreadingHTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8000"))
    Server(("0.0.0.0", port), Handler).serve_forever()
EOF

cat <<'EOF' > tests/__init__.py
# Paquete descubierto por unittest desde la raíz del proyecto.
EOF

cat <<'EOF' > tests/test_app.py
import unittest

from app import response_for


class ResponseTests(unittest.TestCase):
    def test_healthz_esta_saludable(self):
        status, body = response_for("/healthz")
        self.assertEqual(200, status)
        self.assertEqual({"status": "ok"}, body)

    def test_raiz_identifica_el_servicio(self):
        status, body = response_for("/?origen=test")
        self.assertEqual(200, status)
        self.assertEqual("taskflow-cicd", body["service"])

    def test_ruta_desconocida_devuelve_404(self):
        status, body = response_for("/no-existe")
        self.assertEqual(404, status)
        self.assertIn("error", body)


if __name__ == "__main__":
    unittest.main()
EOF

cat <<'EOF' > Dockerfile
# No hay dependencias que compilar: una sola etapa pequeña y sin herramientas
# de build es suficiente. El proceso final nunca ejecuta como root.
FROM python:3.12-alpine

LABEL org.opencontainers.image.title="taskflow-cicd-lab" \
      org.opencontainers.image.description="Build local y push opt-in a Gitea" \
      taskflow.lab="02_lab_docker_build_y_push_dockerhub"

RUN addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app app

WORKDIR /app
COPY --chown=10001:10001 app.py ./

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8000

USER 10001:10001
EXPOSE 8000
CMD ["python", "app.py"]
EOF

cat <<'EOF' > .dockerignore
.git/
.gitea/
.docker-config/
__pycache__/
*.py[cod]
tests/
.live-images
.taskflow-lab-owner
test-results.txt
EOF

cat <<'EOF' > .gitignore
__pycache__/
*.py[cod]
.docker-config/
.live-images
.taskflow-lab-owner
test-results.txt
EOF

cat <<'EOF' > .gitea/workflows/container.yml
name: taskflow-lab-gitea-registry

on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true

env:
  REGISTRY: gitea:3000
  IMAGE_REPOSITORY: taskflow/taskflow-cicd-lab

jobs:
  build-smoke-and-push:
    name: build-smoke-and-push
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - name: Descargar el repositorio sin acciones externas
        uses: builtin:checkout

      - name: Ejecutar pruebas unitarias
        shell: bash
        run: python3 -m unittest discover -v

      - name: Construir la imagen con Docker CLI
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          docker build --tag "$image" .

      - name: Ejecutar smoke test dentro de la red del contenedor
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          container="tf-cicd-registry-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
          cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
          trap cleanup EXIT
          docker run -d --name "$container" \
            --label taskflow.lab=02_lab_docker_build_y_push_dockerhub \
            "$image" >/dev/null
          healthy=0
          for attempt in {1..30}; do
            if docker exec "$container" python -c \
              'import json, urllib.request; r=urllib.request.urlopen("http://127.0.0.1:8000/healthz", timeout=2); assert r.status == 200; assert json.load(r) == {"status": "ok"}'; then
              healthy=1
              break
            fi
            sleep 1
          done
          if [[ "$healthy" != "1" ]]; then
            docker logs --tail 50 "$container" >&2 || true
            exit 1
          fi

      - name: Login y push sólo en main o ejecución manual
        if: >-
          ${{
            (gitea.event_name == 'push' && gitea.ref == 'refs/heads/main') ||
            gitea.event_name == 'workflow_dispatch'
          }}
        shell: bash
        env:
          REGISTRY_USERNAME: ${{ secrets.REGISTRY_USERNAME }}
          REGISTRY_TOKEN: ${{ secrets.REGISTRY_TOKEN }}
        run: |
          set -euo pipefail
          [[ -n "$REGISTRY_USERNAME" && -n "$REGISTRY_TOKEN" ]] || {
            echo "Faltan los secretos locales REGISTRY_USERNAME/REGISTRY_TOKEN" >&2
            exit 1
          }
          logout() { docker logout "$REGISTRY" >/dev/null 2>&1 || true; }
          trap logout EXIT
          printf '%s' "$REGISTRY_TOKEN" | docker login "$REGISTRY" \
            --username "$REGISTRY_USERNAME" --password-stdin
          docker push "$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
EOF

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
Sólo se generaron archivos locales; no hubo build, login ni push.

CONSIGNA (Docker CLI y Gitea Container Registry):
1. Ejecutá python3 -m unittest discover -v.
2. Construí taskflow-cicd-dockerhub:local y verificá USER 10001:10001.
3. Iniciá la imagen y comprobá /healthz con un smoke test.
4. Revisá .gitea/workflows/container.yml: builtin:checkout, Docker CLI,
   gitea:3000/taskflow y secretos REGISTRY_USERNAME/REGISTRY_TOKEN.
5. El answers hace build+smoke local; sólo RUN_GITEA_LIVE=1 publica y
   vuelve a descargar un tag único en localhost:3000/taskflow.
=================================================================
EOF
