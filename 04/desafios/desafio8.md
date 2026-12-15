# Desafío 08 — Node.js Express: npm, package.json, package-lock.json, Jest

**Módulo:** 04 — Gitea Actions / CI-CD
**Lab:** 08_lab_nodejs_express_npm
**Tiempo estimado:** 45 min

---

## Objetivo

Implementar una pipeline completa de CI/CD para una API Node.js con Express,
cubriendo: gestión de dependencias con npm (package.json + package-lock.json),
testing con Jest + supertest, build multi-stage Docker y publicación
opt-in en registry local.

---

## Contexto

El mismo microservicio de calculadora (suma/resta) debe migrarse a Node.js
para evaluar el ecosistema JavaScript en la organización. Requisitos:

1. **Lockfile obligatorio**: package-lock.json generado por `npm ci`.
2. **Tests automatizados**: Jest + supertest cubriendo endpoints.
3. **Builds reproducibles**: Multi-stage, solo deps de producción en runtime.
4. **Publicación controlada**: Tag por commit SHA, registry local, opt-in.

---

## Requisitos técnicos

### 1. package.json
```json
{
  "name": "calculadora-express",
  "version": "1.0.0",
  "main": "src/index.js",
  "scripts": {
    "start": "node src/index.js",
    "test": "jest --verbose --coverage=false"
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
```

### 2. API Express (`src/index.js`)
- Endpoints: `GET /healthz`, `GET /`, `POST /suma`, `POST /resta`
- Validación de tipos (a y b deben ser números)
- Puerto 3000, host 0.0.0.0

### 3. Tests (`tests/app.test.js`)
- Jest + supertest
- Casos: healthz, root, suma (positivos, negativos, decimales),
  resta, validación de tipos (error 400 si no son números)
- Ejecución: `npm test`

### 4. Dockerfile multi-stage
- **Builder**: node:20-alpine, `npm ci --omit=dev` en /install
- **Final**: node:20-alpine, copia node_modules de /install
- USER 10001:10001, puerto 3000

### 5. Workflow Gitea (`.gitea/workflows/nodejs-express.yml`)
- `builtin:checkout` + `actions/setup-node@v4` (Node 20, cache npm)
- `npm ci` → `npm test` → docker build → smoke test
- Push opt-in: main o dispatch, tag `$GITEA_SHA`, registry `localhost:5000`
- Solo `builtin:checkout` y `actions/setup-node@v4` como `uses`

### 6. package-lock.json
- Generado automáticamente por `npm ci`
- Verificado en workflow (existe y se usa cache)

---

## Entregables

1. Código completo en `/tmp/lab-cicd-nodejs-express/`
2. Ejecución exitosa:
   ```bash
   bash 04/soluciones/08_lab_nodejs_express_npm.answers.sh
   ```
3. Modo live opcional:
   ```bash
   RUN_GITEA_LIVE=1 bash 04/soluciones/08_lab_nodejs_express_npm.answers.sh
   ```
4. Limpieza:
   ```bash
   bash 04/cleanup/08_lab_nodejs_express_npm.cleanup.sh
   CLEANUP_GITEA_LIVE=1 bash 04/cleanup/08_lab_nodejs_express_npm.cleanup.sh
   ```

---

## Criterios de evaluación

| Ítem | Peso |
|------|------|
| API Express funcional con validación de tipos | 20% |
| package.json + package-lock.json correctos | 15% |
| Tests Jest + supertest pasando | 20% |
| Dockerfile multi-stage (solo prod deps en runtime) | 15% |
| Workflow Gitea: npm ci, setup-node cache, builtin:checkout | 15% |
| Smoke test (healthz, suma, resta) | 15% |

---

## Referencias

- [npm ci](https://docs.npmjs.com/cli/v10/commands/npm-ci)
- [Jest](https://jestjs.io/)
- [supertest](https://github.com/ladjs/supertest)
- [Docker Node.js](https://docs.docker.com/language/nodejs/)
- [Gitea Actions Node.js](https://docs.gitea.com/usage/actions/examples)

---

*Generado automáticamente para el curso DevOps TaskFlow — Módulo 04*