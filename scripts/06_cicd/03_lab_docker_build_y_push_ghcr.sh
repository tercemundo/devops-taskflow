#!/usr/bin/env bash
# ============================================================================
# LAB 03 — Docker build, push y pull contra registry:2 local con Gitea Actions
# Genera archivos exclusivamente en /tmp/lab-cicd-ghcr (nombre histórico).
# No construye imágenes, no inicia contenedores, no publica ni consulta Gitea.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-ghcr"
EXPECTED_WORK_DIR="/tmp/lab-cicd-ghcr"
OWNER="03_lab_docker_build_y_push_ghcr"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" && "$WORK_DIR" != "/" ]] || {
  echo "ERROR: ruta inesperada, no se escribe ni borra nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" && ! -f "$WORK_DIR/.taskflow-lab-owner" ]]; then
  echo "ERROR: $WORK_DIR ya existe sin la marca de este lab; no se sobrescribe." >&2
  exit 1
fi
if [[ -e "$WORK_DIR/.taskflow-lab-owner" ]]; then
  grep -Fxq "$OWNER" "$WORK_DIR/.taskflow-lab-owner" || {
    echo "ERROR: la marca de propiedad no coincide; se preserva $WORK_DIR" >&2
    exit 1
  }
fi

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/tests" "$WORK_DIR/.gitea/workflows" "$WORK_DIR/state"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > app.py
#!/usr/bin/env python3
"""API mínima para comprobar la imagen recuperada del registry local."""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def response_for(path):
    route = path.split("?", 1)[0]
    if route == "/healthz":
        return 200, {"status": "ok", "registry": "local"}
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


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8000"))
    server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    server.daemon_threads = True
    server.serve_forever()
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
        self.assertEqual({"status": "ok", "registry": "local"}, body)

    def test_query_no_cambia_la_ruta(self):
        status, _body = response_for("/healthz?origen=test")
        self.assertEqual(200, status)

    def test_ruta_desconocida_devuelve_404(self):
        status, body = response_for("/no-existe")
        self.assertEqual(404, status)
        self.assertIn("error", body)


if __name__ == "__main__":
    unittest.main()
EOF

cat <<'EOF' > Dockerfile
FROM python:3.12-alpine

LABEL org.opencontainers.image.title="taskflow-cicd-registry-local" \
      taskflow.lab="03_lab_docker_build_y_push_ghcr"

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
__pycache__/
*.py[cod]
tests/
state/
.live-images
.taskflow-lab-owner
EOF

cat <<'EOF' > .gitignore
__pycache__/
*.py[cod]
.live-images
state/
EOF

cat <<'EOF' > .gitea/workflows/registry-local.yml
name: taskflow-lab-registry-local

# Manual: declarar el workflow no publica imágenes ni crea runs.
on:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: taskflow-registry-${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: false

jobs:
  build-push-pull:
    # runner5-dind ya existe: ubuntu-latest selecciona su backend de contenedor.
    runs-on: ubuntu-latest
    timeout-minutes: 20
    container:
      # El job y registry:5000 deben compartir esta red Docker.
      # En DinD, host es el namespace del contenedor runner, no el host físico.
      options: --network host
    steps:
      - name: Checkout integrado, sin acciones externas
        uses: builtin:checkout

      - name: Ejecutar pruebas antes de construir
        run: python3 -m unittest discover -v

      - name: Build, push, borrado de la referencia y pull real
        shell: bash
        env:
          IMAGE_REF: registry:5000/taskflow-cicd-lab:run-${{ gitea.run_id }}-${{ gitea.run_attempt }}
        run: |
          set -euo pipefail
          [[ "$IMAGE_REF" != *:latest ]] || { echo "tag latest prohibido" >&2; exit 1; }
          docker build --tag "$IMAGE_REF" .
          docker push "$IMAGE_REF"
          # Quitar sólo el tag obliga a consultar el manifiesto en el próximo pull.
          docker image rm "$IMAGE_REF"
          docker pull "$IMAGE_REF"
          docker image inspect "$IMAGE_REF" --format '{{.Config.User}}'
          printf 'Publicada y recuperada: %s\n' "$IMAGE_REF"
EOF

cat <<'EOF' > dind-daemon.example.json
{
  "insecure-registries": [
    "registry:5000"
  ]
}
EOF

cat <<EOF
=================================================================
ESCENARIO REGISTRY:2 LOCAL LISTO EN: $WORK_DIR
CONSIGNA (build local + tag único + push/pull en registry aislado):
1. Revisá tests, Dockerfile y .gitea/workflows/registry-local.yml.
2. El workflow usa builtin:checkout y publica en registry:5000 desde jobs de
   el namespace de red del runner DinD; no descarga acciones de GitHub.
3. El answers por defecto sólo hace checks estáticos. El modo live exige:
   RUN_GITEA_LIVE=1 bash soluciones/06_cicd/03_lab_docker_build_y_push_ghcr.answers.sh
4. Live crea/usa taskflow-cicd-registry (registry:2), publica sólo en
   127.0.0.1:5000, recupera el tag único y prueba /healthz. No requiere token.
5. registry:5000 usa HTTP: el daemon DinD aislado debe admitir sólo ese
   insecure-registry (ver dind-daemon.example.json). No cambies el daemon host.
6. El cleanup elimina únicamente contenedores, tags e imágenes propios del lab.
   Nunca toca Gitea Container Registry, la red, runners ni otros recursos.
NO se ejecutó Docker, no se publicó ninguna imagen ni se consultó Gitea.
=================================================================
EOF
