# Solución — `00_setup_entorno_integrador.sh`

**Script generador:** `scripts/10_app_integrador/00_setup_entorno_integrador.sh`
**Escenario:** ninguno (no crea directorios: prepara y verifica el entorno)
**Tema:** dejar el terreno listo para los labs 01–05: toolchain, clúster k3d con
Traefik, registry local y —lo más importante— que los **nodos del clúster**
puedan bajar imágenes del registry.

> **Alcance.** No despliega la app ni crea namespaces. Es un chequeo
> **idempotente**: si la conectividad del registry falta, la repara sin recrear
> el clúster. Validación: `bash soluciones/10_app_integrador/00_setup_entorno_integrador.answers.sh`.

---

## 1. Qué comprueba (y por qué)

```text
toolchain      docker, kubectl, helm, k3d, curl, python3
clúster        k3d tf-lab responde + ingressClass traefik
registry       :5000 responde /v2/
red            registry en k3d-tf-lab (alcanzable desde los nodos)
containerd     certs.d HTTP en cada nodo
pull real      crictl pull desde un nodo (no desde el host)
```

| Chequeo | Si falla, qué rompe después |
|---|---|
| `ingressClass traefik` | El Ingress del lab 04 queda sin controlador (404 eterno) |
| registry en la red | `ImagePullBackOff` en los labs 03–05 |
| `certs.d` HTTP | `server gave HTTP response to HTTPS client` al bajar la imagen |
| pull real | El push "exitoso" del lab 02 esconde un `ImagePullBackOff` futuro |

---

## 2. El problema central: el clúster no ve `127.0.0.1:5000`

El registry vive **fuera** del clúster, en el host. Dentro de un pod,
`localhost`/`127.0.0.1` es **el propio pod**, no el host:

```text
host                          clúster k3d
┌─────────────────┐          ┌──────────────────────────────┐
│ registry :5000  │          │ pod → localhost:5000 ✗ (él mismo) │
│ (127.0.0.1)     │          │                              │
└─────────────────┘          └──────────────────────────────┘
        │                              ▲
        └──── red k3d-tf-lab ──────────┘
              (nombre: taskflow-cicd-registry:5000)
```

La solución es **aditiva** (sin recrear el clúster), en dos pasos:

**1. Conectar el contenedor del registry a la red del clúster.**

```bash
docker network connect k3d-tf-lab taskflow-cicd-registry
# ahora el nombre resuelve: taskflow-cicd-registry:5000
```

**2. Decirle a containerd que ese host es HTTP.**

```toml
# /var/lib/rancher/k3s/agent/etc/containerd/certs.d/taskflow-cicd-registry:5000/hosts.toml
server = "http://taskflow-cicd-registry:5000"

[host."http://taskflow-cicd-registry:5000"]
  capabilities = ["pull", "resolve", "push"]
```

Sin el segundo paso, containerd asume **HTTPS** y el registry (HTTP plano)
responde con texto claro:

```text
failed to do request: ... server gave HTTP response to HTTPS client
```

> **Por qué los dos pasos.** El primero resuelve el **nombre**; el segundo
> define el **esquema** (HTTP vs HTTPS). Con uno solo, el pull sigue fallando:
> o no resuelve, o intenta TLS contra un puerto sin TLS.

---

## 3. Verificar de verdad: pull desde un nodo

Un `docker pull` en el host no prueba nada: el clúster usa **containerd**, no el
daemon de Docker. Se prueba con `crictl` **dentro** de un nodo:

```bash
docker exec k3d-tf-lab-server-0 \
  crictl pull taskflow-cicd-registry:5000/taskflow-api:1.0.0
# Image is up to date for sha256:...
```

```text
host:      docker pull  → usa el daemon de Docker
nodo k3d:  crictl pull  → usa containerd (lo que realmente corre los pods)
```

> **La lección.** Probar el camino que usa el clúster, no el cómodo. Un pull que
> funciona en el host puede fallar en el nodo por DNS, `certs.d` o red.

---

## 4. Cómo se referencia la imagen (para los labs siguientes)

| Contexto | Referencia |
|---|---|
| Desde el host (`docker build/push`) | `127.0.0.1:5000/taskflow-api:<tag>` |
| Desde el clúster (manifiestos/chart) | `taskflow-cicd-registry:5000/taskflow-api:<tag>` |

Por eso `app/k8s/*.yaml` y el chart Helm usan
`taskflow-cicd-registry:5000/...`. Usar `localhost:5000` en un manifiesto es un
`ImagePullBackOff` garantizado.

---

## 5. Verificaciones del `answers.sh`

| # | Verificación |
|---|---|
| 1 | Las 6 herramientas están en el `PATH` |
| 2 | El clúster responde y existe `ingressClass traefik` |
| 3 | El registry responde en `127.0.0.1:5000` |
| 4 | El registry está en la red `k3d-tf-lab` (si no, se conecta) |
| 5 | `certs.d` HTTP configurado en cada nodo (si no, se configura) |
| 6 | **Pull real** desde un nodo con `crictl` |

```text
RESULTADO: entorno listo para los labs 01..05
```

> Si el paso 6 avisa "aún no hay taskflow-api:1.0.0", es correcto antes del lab
> 02: no es un fallo, sólo indica que la imagen todavía no se publicó.

---

## 6. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `kubectl: command not found` | `PATH` sin `devops-taskflow-tools/bin` | `export PATH=/home/devops/devops-taskflow-tools/bin:$PATH` |
| `ingressClass traefik` no existe | Clúster recreado sin Traefik | Recrear con Traefik o instalar el controlador |
| registry no responde | Stack del módulo 06 apagado | Levantarlo |
| `server gave HTTP response to HTTPS client` | Falta `certs.d/hosts.toml` | Configurarlo (paso 5 del answers) |
| `no such host: taskflow-cicd-registry` | Registry fuera de `k3d-tf-lab` | `docker network connect` |
| Pull OK en host, falla en pods | Se probó Docker, no containerd | Probar con `crictl` en el nodo |

---

## 7. Notas de seguridad

- Los pasos son **aditivos y reversibles**: `docker network disconnect` deshace
  la conexión; el `hosts.toml` se puede borrar.
- No se reinicia el clúster ni se toca ningún namespace de trabajo.
- No se imprimen credenciales: el registry local del curso no usa auth.
