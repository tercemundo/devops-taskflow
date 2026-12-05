# Solución — `04_lab_ingress_microservicios.sh`

**Script generador:** `scripts/10_app_integrador/04_lab_ingress_microservicios.sh`
**Escenario creado en:** `/tmp/lab-app-ingress`
**Tema:** exponer el stack por un **Ingress de Traefik** y repartir un mismo
host entre **dos microservicios** por path (`/` → frontend, `/audit` →
audit-worker), con `stripPrefix`.

> **Alcance.** El lab 03 dejó el stack corriendo. Este agrega **sólo la capa de
> exposición**: dos Ingress y un Middleware. La `answers.sh` verifica por el
> Ingress real, no por `port-forward`. Cleanup con
> `APP_CLEANUP_CONFIRM=/tmp/lab-app-ingress`.

---

## 1. Qué cambia respecto del lab 03

En el lab 03 se llegaba por `port-forward` (un túnel de `kubectl`). Eso sirve
para probar, pero **no** es cómo un usuario real entra al servicio: hace falta
un punto de entrada estable en el puerto 80/443 con reglas de enrutado. Ese es
el Ingress.

```text
        usuario                 Traefik (Ingress)          Services
          │                          │
   Host: taskflow.local ─────────►  ├─ path /       ──► frontend:8080  ──► backend:8000
          │                          ├─ path /api/   ──► (lo hace el frontend)
          │                          └─ path /audit  ──► audit-worker:8001
          ▼                          (stripPrefix /audit)
     navegador                       kube-system/traefik
```

| Antes (lab 03) | Ahora (lab 04) |
|---|---|
| `kubectl port-forward` | Ingress con `host` + reglas de path |
| Túnel efímero | Punto de entrada estable |
| Un solo consumidor | Todos los pods del Service, balanceados por Traefik |

---

## 2. El Ingress del frontend

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: taskflow
  namespace: taskflow-app
spec:
  ingressClassName: traefik          # ← el ingressClass real del k3d
  rules:
    - host: taskflow.local
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: frontend
                port: {number: 8080}
```

Todo entra al **frontend**. El frontend (nginx) sirve la SPA y hace
`proxy_pass` de `/api/` al `backend-api:8000`. Por eso el Ingress del backend no
existe: el frontend es el único borde que conoce el mundo exterior.

> **Por qué `ingressClassName: traefik` y no `nginx`.** Este clúster (k3d) trae
> Traefik como controlador; no hay nginx-ingress. Un `Ingress` sin
> `ingressClassName` queda **sin controlador** y nunca se enruta. El k3d del
> curso usa `traefik`.

---

## 3. Repartir un host entre dos microservicios

El audit-worker es el segundo microservicio. En el lab 03 lo probábamos
llamándolo por DNS interno. Acá lo exponemos **en el mismo host**, en `/audit`:

```yaml
# Ingress taskflow-audit
- path: /audit
  pathType: Prefix
  backend: {service: {name: audit-worker, port: {number: 8001}}}
```

Pero el audit-worker define sus rutas como `/health/live` y `/events` (**sin**
`/audit`). Sin quitar el prefijo, Traefik pediría `/audit/health/live` al
servicio y recibiría un 404. Se usa un **Middleware** `stripPrefix`:

```yaml
apiVersion: traefik.io/v1alpha1
kind: Middleware
metadata:
  name: strip-audit
spec:
  stripPrefix:
    prefixes: ["/audit"]
```

```yaml
annotations:
  traefik.ingress.kubernetes.io/router.middlewares: taskflow-app-strip-audit@kubernetescrd
```

> **La referencia `namespace-nombre@kubernetescrd`.** Traefik nombra los
> Middleware como CRD con el formato `<namespace>-<nombre>@kubernetescrd`. Si se
> escribe mal, el Ingress **se acepta** pero la ruta da 404 y el error sólo
> aparece en los logs de Traefik. La `answers.sh` verifica el resultado real: que
> `/audit/health/live` devuelva `{"status":"ok"}` del audit-worker.

---

## 4. Cómo se prueba sin tocar `/etc/hosts`

El Ingress enruta por el header `Host`. Para no escribir en `/etc/hosts`, se
manda el header explícito contra el puerto del host que publica Traefik:

```bash
PORT=$(docker ps --filter name=k3d-tf-lab-serverlb --format '{{.Ports}}' \
  | grep -oE '0\.0\.0\.0:[0-9]+->80/tcp' | sed -E 's/.*:([0-9]+)->80.*/\1/' | head -1)
# PORT=18082 en este entorno

curl -s -H 'Host: taskflow.local' http://127.0.0.1:$PORT/                 # SPA
curl -s -H 'Host: taskflow.local' http://127.0.0.1:$PORT/api/tasks        # API
curl -s -H 'Host: taskflow.local' http://127.0.0.1:$PORT/audit/health/live
```

```text
/                 -> 200 (text/html)
/api/tasks        -> 200 (JSON)
/audit/health/live -> {"status":"ok"}
```

> **Un bug de parsing que salió acá.** `grep -oE '[0-9]+'` sobre
> `0.0.0.0:18082->80/tcp` devuelve primero el `0` de `0.0.0.0`, no el `18082`.
> Hay que extraer con `sed -E 's/.*:([0-9]+)->80.*/\1/'`. El `port-forward`
> "funcionaba" porque el puerto se fijaba a mano; el Ingress real expuso el
> error.

---

## 5. Un host desconocido no debe caer en taskflow

Si ningún router matchea el `Host`, Traefik responde **404**. Es la prueba de
que el enrutado es por host y no un catch-all:

```bash
curl -s -o /dev/null -w '%{http_code}' -H 'Host: otro.local' http://127.0.0.1:$PORT/
# 404
```

> **Por qué importa.** Un `host` mal escrito o un `defaultBackend` accidental
> haría que *cualquier* dominio llegue a tu app. Verificar el 404 de un host
> ajeno confirma que la regla es específica.

---

## 6. Verificaciones del `answers.sh`

| # | Verificación |
|---|---|
| 1 | Escenario y stack base (lab 03) presentes |
| 2 | Puerto del host de Traefik descubierto |
| 3 | Los dos Ingress existen, clase `traefik`, host correcto |
| 4 | Middleware `strip-audit` con prefijo `/audit` |
| 5 | Ruta `/` responde 200 tras propagarse |
| 6 | `GET /` devuelve `text/html` y contiene `#root` (SPA) |
| 7 | `POST` + `GET /api/tasks` persisten la tarea |
| 8 | `/audit/health/live` llega al audit-worker (stripPrefix OK) |
| 9 | Host desconocido → 404 |
| 10 | El evento de `/api/` aparece en el log del audit-worker |

```text
RESULTADO: todas las verificaciones OK
```

---

## 7. Limpieza

```bash
# sólo lista
bash cleanup/10_app_integrador/04_lab_ingress_microservicios.cleanup.sh

# borra SOLO Ingress + Middleware + escenario (el stack del lab 03 sigue)
APP_CLEANUP_CONFIRM=/tmp/lab-app-ingress \
  bash cleanup/10_app_integrador/04_lab_ingress_microservicios.cleanup.sh
```

- No borra Deployments/Services/namespace: eso es del lab 03.
- Verifica la marca `taskflow.io/lab-owner` en cada Ingress antes de borrar.

---

## 8. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| Ingress existe pero 404 siempre | Falta `ingressClassName: traefik` | Agregarlo (o el `ingressClass` por defecto) |
| `/audit/...` da 404 | `stripPrefix` mal escrito o sin la anotación | Revisar `router.middlewares` y el nombre `ns-nombre@kubernetescrd` |
| `/api/` da 502 | El frontend no alcanza el backend | Probar `/api/` por `port-forward` al frontend |
| Todo da 404 | El host no coincide exacto | `Host` debe ser `taskflow.local` (sin puerto) |
| `port`=0 al descubrir el puerto | `grep [0-9]+` agarra el `0` de `0.0.0.0` | Usar `sed` para extraer `->80` |
| Cambios no se aplican | Traefik cachea rutas unos segundos | Esperar 1–2 s y reintentar |
| `pathType: ImplementationSpecific` | Comportamiento depende del controlador | Usar `Prefix`/`Exact` explícito |

---

## 9. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| HTTP en `:18082` | TLS con cert-manager (Let's Encrypt) + redirect 80→443 |
| Host falso (`taskflow.local`) | DNS real + dominios por entorno |
| Sin límites de tráfico | Rate limiting y WAF (Middleware/plugin) |
| Health `/audit` público sin auth | Autenticación en el borde (ForwardAuth/OAuth) |
| Un Ingress por servicio | Gateway API (HTTPRoute) como estándar moderno |
| Sin timeouts afinados | `proxy-read-timeout`, retries y circuit breaking |
