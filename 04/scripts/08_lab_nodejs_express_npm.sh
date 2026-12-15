#!/usr/bin/env bash
# ============================================================================
# LAB 08 — Node.js/Express: npm, package.json, package-lock.json, tests
# Genera una API de sumas/restas con Express, tests con Jest,
# build multi-stage, y push opt-in a registry local (localhost:5000).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-nodejs-express"
EXPECTED_WORK_DIR="/tmp/lab-cicd-nodejs-express"
OWNER="08_lab_nodejs_express_npm"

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
mkdir -p "$WORK_DIR/tests" "$WORK_DIR/.gitea/workflows" "$WORK_DIR/src"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- package.json ---
cat <<'EOF' > package.json
{
  "name": "calculadora-express",
  "version": "1.0.0",
  "description": "API de sumas y restas con Express - TaskFlow CI/CD",
  "main": "src/index.js",
  "scripts": {
    "start": "node src/index.js",
    "test": "jest --verbose --coverage=false",
    "test:watch": "jest --watch"
  },
  "keywords": ["express", "calculator", "taskflow", "ci-cd"],
  "author": "TaskFlow Course",
  "license": "MIT",
  "dependencies": {
    "express": "^4.19.2"
  },
  "devDependencies": {
    "jest": "^29.7.0",
    "supertest": "^7.0.0"
  },
  "engines": {
    "node": ">=20.0.0"
  }
}
EOF

# --- src/index.js: Express con sumas, restas, healthcheck ---
cat <<'EOF' > src/index.js
/** API Express: suma, resta y healthcheck. */
const express = require('express');

const app = express();
app.use(express.json());

const PORT = process.env.PORT || 3000;

app.get('/healthz', (req, res) => {
  res.json({ status: 'ok', service: 'calculadora-express' });
});

app.get('/', (req, res) => {
  res.json({
    service: 'calculadora-express',
    endpoints: {
      suma: 'POST /suma {a, b}',
      resta: 'POST /resta {a, b}',
      health: 'GET /healthz',
    },
  });
});

app.post('/suma', (req, res) => {
  const { a, b } = req.body;
  if (typeof a !== 'number' || typeof b !== 'number') {
    return res.status(400).json({ error: 'a y b deben ser números' });
  }
  res.json({ operacion: 'suma', a, b, resultado: a + b });
});

app.post('/resta', (req, res) => {
  const { a, b } = req.body;
  if (typeof a !== 'number' || typeof b !== 'number') {
    return res.status(400).json({ error: 'a y b deben ser números' });
  }
  res.json({ operacion: 'resta', a, b, resultado: a - b });
});

if (require.main === module) {
  app.listen(PORT, '0.0.0.0', () => {
    console.log(`Calculadora Express escuchando en puerto ${PORT}`);
  });
}

module.exports = app;
EOF

# --- tests/app.test.js: Jest + supertest ---
cat <<'EOF' > tests/app.test.js
/** Tests con Jest + supertest. */
const request = require('supertest');
const app = require('../src/index');

describe('Healthcheck', () => {
  test('GET /healthz devuelve ok', async () => {
    const res = await request(app).get('/healthz');
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ status: 'ok', service: 'calculadora-express' });
  });
});

describe('Info raíz', () => {
  test('GET / devuelve info del servicio', async () => {
    const res = await request(app).get('/');
    expect(res.status).toBe(200);
    expect(res.body.service).toBe('calculadora-express');
    expect(res.body.endpoints).toHaveProperty('suma');
    expect(res.body.endpoints).toHaveProperty('resta');
  });
});

describe('Operaciones matemáticas', () => {
  test('POST /suma con positivos', async () => {
    const res = await request(app)
      .post('/suma')
      .send({ a: 2.5, b: 3.1 })
      .set('Content-Type', 'application/json');
    expect(res.status).toBe(200);
    expect(res.body.operacion).toBe('suma');
    expect(res.body.resultado).toBeCloseTo(5.6);
  });

  test('POST /suma con negativos', async () => {
    const res = await request(app)
      .post('/suma')
      .send({ a: -10, b: 5 });
    expect(res.status).toBe(200);
    expect(res.body.resultado).toBe(-5);
  });

  test('POST /resta', async () => {
    const res = await request(app)
      .post('/resta')
      .send({ a: 10, b: 4 });
    expect(res.status).toBe(200);
    expect(res.body.resultado).toBe(6);
  });

  test('POST /resta con decimales', async () => {
    const res = await request(app)
      .post('/resta')
      .send({ a: 5.5, b: 2.2 });
    expect(res.status).toBe(200);
    expect(res.body.resultado).toBeCloseTo(3.3);
  });

  test('POST /suma valida tipos', async () => {
    const res = await request(app)
      .post('/suma')
      .send({ a: 'dos', b: 3 });
    expect(res.status).toBe(400);
    expect(res.body.error).toBeDefined();
  });
});
EOF

# --- jest.config.js ---
cat <<'EOF' > jest.config.js
module.exports = {
  testEnvironment: 'node',
  testMatch: ['**/tests/**/*.test.js'],
  verbose: true,
  collectCoverage: false,
  testTimeout: 10000,
};
EOF

# --- Dockerfile multi-stage Node.js ---
cat <<'EOF' > Dockerfile
# ============================================================================
# Multi-stage Node.js: install deps -> runtime ligero
# ============================================================================
# ---- build stage: instala dependencias de producción ----
FROM node:20-alpine AS builder

WORKDIR /install
COPY package*.json ./
RUN npm ci --omit=dev --ignore-scripts

# ---- final stage: solo runtime + node_modules de producción ----
FROM node:20-alpine

LABEL org.opencontainers.image.title="taskflow-cicd-nodejs-express" \
      org.opencontainers.image.description="Express calculadora con npm, Jest" \
      taskflow.lab="08_lab_nodejs_express_npm"

RUN addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app app

WORKDIR /app

# Copia node_modules de producción del builder
COPY --from=builder /install/node_modules ./node_modules

# Copia código de la aplicación
COPY --chown=10001:10001 src/ ./src/
COPY --chown=10001:10001 package*.json ./

ENV NODE_ENV=production \
    PORT=3000

USER 10001:10001
EXPOSE 3000
CMD ["node", "src/index.js"]
EOF

# --- .dockerignore ---
cat <<'EOF' > .dockerignore
.git/
.gitea/
.docker-config/
node_modules/
npm-debug.log*
.coverage/
tests/
.live-images
.taskflow-lab-owner
Dockerfile
EOF

# --- .gitignore ---
cat <<'EOF' > .gitignore
node_modules/
npm-debug.log*
.docker-config/
.live-images
.taskflow-lab-owner
coverage/
EOF

# --- Workflow Gitea: npm ci, jest, build, push opt-in ---
cat <<'EOF' > .gitea/workflows/nodejs-express.yml
name: taskflow-nodejs-express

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
  REGISTRY: localhost:5000
  IMAGE_REPOSITORY: taskflow/nodejs-express-calculadora

jobs:
  build-test:
    name: build-test
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Configurar Node.js 20
        uses: actions/setup-node@v4
        with:
          node-version: '20'
          cache: 'npm'

      - name: Instalar dependencias (incluye devDependencies para tests)
        shell: bash
        run: npm ci

      - name: Ejecutar pruebas unitarias con Jest
        shell: bash
        run: npm test

      - name: Construir la imagen con Docker CLI
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          docker build --tag "$image" .

      - name: Smoke test del contenedor
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          container="tf-cicd-express-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
          cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
          trap cleanup EXIT
          docker run -d --name "$container" \
            --label taskflow.lab=08_lab_nodejs_express_npm \
            -p 3000:3000 \
            "$image" >/dev/null
          healthy=0
          for attempt in {1..30}; do
            if curl -sf "http://127.0.0.1:3000/healthz" | grep -q '"status":"ok"'; then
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

# Generar package-lock.json inicial
npm install --package-lock-only >/dev/null 2>&1 || true

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
Se generaron: package.json, package-lock.json, src/index.js,
tests/app.test.js, Dockerfile multi-stage, .gitea/workflows/nodejs-express.yml.

CONSIGNA (Node.js/Express, npm, package.json, package-lock.json, Jest):
1. Ejecutá npm ci && npm test (Jest + supertest).
2. Construí la imagen multi-stage: docker build -t nodejs-express:local .
3. Verificá que no corre como root (USER 10001:10001).
4. Iniciá el contenedor y probá: /healthz, POST /suma, POST /resta.
5. Revisá package.json (dependencias, scripts), package-lock.json (lockfile),
   y el workflow: builtin:checkout, npm ci, npm test, push opt-in a localhost:5000.
6. El answers hace npm ci, test, build, smoke local; RUN_GITEA_LIVE=1 publica y descarga.
=================================================================
EOF