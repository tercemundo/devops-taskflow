# Desafío 07 — Python FastAPI: pip, pytest, Swagger, Trivy

**Módulo:** 04 — Gitea Actions / CI-CD
**Lab:** 07_lab_python_fastapi_pip_trivy
**Tiempo estimado:** 45 min

---

## Objetivo

Implementar una pipeline completa de CI/CD para una API Python con FastAPI,
cubriendo: gestión de dependencias con pip y requirements.txt, testing
automatizado con pytest, documentación OpenAPI/Swagger automática,
escaneo de vulnerabilidades con Trivy, build multi-stage Docker y
publicación opt-in en registry local.

---

## Contexto

Has sido contratado para montar la pipeline de una API de cálculo
(suma y resta) que servirá como microservicio interno. El equipo de
seguridad exige:

1. **Dependencias reproducibles**: requirements.txt con versiones fijas.
2. **Tests obligatorios**: pytest con cobertura de endpoints.
3. **Documentación viva**: Swagger/OpenAPI automático en /docs.
4. **Seguridad**: Trivy debe escanear la imagen y fallar si hay
   vulnerabilidades HIGH/CRITICAL.
5. **Builds limpios**: Multi-stage Docker, usuario no root.
6. **Publicación controlada**: Solo en main o workflow_dispatch, tag
   por commit SHA, registry local.

---

## Requisitos técnicos

### 1. requirements.txt
```
fastapi==0.110.0
uvicorn[standard]==0.29.0
pytest==8.2.0
httpx==0.27.0
```

### 2. API FastAPI (`app/main.py`)
- Endpoints: `GET /healthz`, `GET /`, `POST /suma`, `POST /resta`
- Modelos Pydantic para request/response
- Swagger automático en `/docs`, OpenAPI JSON en `/openapi.json`
- Puerto 8000, host 0.0.0.0

### 3. Tests (`tests/test_app.py`)
- pytest + httpx (TestClient)
- Casos: healthz, root, suma (positivos, negativos, decimales),
  resta (positivos, decimales), validación OpenAPI schema
- Ejecución: `python -m pytest tests/ -v`

### 4. Dockerfile multi-stage
- **Builder**: python:3.12-alpine, instala deps en /install
- **Final**: python:3.12-alpine, copia /install, USER 10001:10001
- No root, sin herramientas de build en runtime

### 5. Workflow Gitea (`.gitea/workflows/python-fastapi.yml`)
- Triggers: push, pull_request, workflow_dispatch
- `builtin:checkout` únicamente
- Steps: pytest → docker build → Trivy (HIGH/CRITICAL) → smoke test
- Push opt-in: solo main o dispatch, tag `$GITEA_SHA`, registry `localhost:5000`
- Secretos: `REGISTRY_USERNAME`, `REGISTRY_TOKEN` via stdin

### 6. Trivy
- Instalación automática si no está presente
- `--severity HIGH,CRITICAL --exit-code 1 --no-progress`
- Falla el build si encuentra vulnerabilidades críticas

---

## Entregables

1. **Código fuente** completo en `/tmp/lab-cicd-python-fastapi/`
2. **Ejecución exitosa** del answers script:
   ```bash
   bash 04/soluciones/07_lab_python_fastapi_pip_trivy.answers.sh
   ```
3. **Modo live opcional** (si hay registry local):
   ```bash
   RUN_GITEA_LIVE=1 bash 04/soluciones/07_lab_python_fastapi_pip_trivy.answers.sh
   ```
4. **Limpieza**:
   ```bash
   bash 04/cleanup/07_lab_python_fastapi_pip_trivy.cleanup.sh
   # Con registry:
   CLEANUP_GITEA_LIVE=1 bash 04/cleanup/07_lab_python_fastapi_pip_trivy.cleanup.sh
   ```

---

## Criterios de evaluación

| Ítem | Peso |
|------|------|
| API funcional con endpoints correctos | 20% |
| Tests pytest pasando (cobertura endpoints) | 20% |
| Dockerfile multi-stage + non-root | 15% |
| Workflow Gitea correcto (builtin:checkout, Trivy, opt-in) | 20% |
| Trivy escaneando HIGH/CRITICAL y fallando si corresponde | 15% |
| Smoke test válido (healthz, suma, resta, Swagger) | 15% |

---

## Referencias

- [FastAPI docs](https://fastapi.tiangolo.com/)
- [pytest](https://docs.pytest.org/)
- [Trivy](https://aquasecurity.github.io/trivy/)
- [Gitea Actions](https://docs.gitea.com/usage/actions/overview)
- [Docker multi-stage](https://docs.docker.com/build/building/multi-stage/)

---

*Generado automáticamente para el curso DevOps TaskFlow — Módulo 04*