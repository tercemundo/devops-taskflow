## 1. Preparación del monorepo
El Lab 01 arma en `/tmp/lab-app-ci` un repositorio Git independiente con la aplicación completa: backend FastAPI, audit-worker y frontend React copiados tal como están en el repo, sin artefactos de build ni entornos virtuales. Inicializa Git con un commit inicial y deja el escenario listo para trabajar.

## 2. Workflow de CI por servicio
Escribe `.gitea/workflows/ci.yml` con tres jobs en paralelo: `backend` corre pytest en `app/backend-api`, `audit` corre pytest en `app/audit-worker`, y `frontend` compila con npm en `app/frontend`. Cada job usa su `working-directory`, instala dependencias en un venv aislado y muestra un resumen al final. La concurrencia cancela runs previos en la misma ref.

## 3. Validación local y corrida real
La respuesta verifica la sintaxis con actionlint (ignorando extensiones propias de Gitea), corre los tests localmente igual que el runner, y opcionalmente con `RUN_GITEA_LIVE=1` publica el repo en Gitea, hace push y espera el run real. En la validación local: 9 tests del backend pasan, 5 del audit-worker pasan, y el frontend compila generando `dist/index.html`. El workflow queda listo para integrarse en el pipeline completo.