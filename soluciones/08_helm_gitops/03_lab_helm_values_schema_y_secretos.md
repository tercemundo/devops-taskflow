# Solución — `03_lab_helm_values_schema_y_secretos.sh`

**Script generador:** `scripts/08_helm_gitops/03_lab_helm_values_schema_y_secretos.sh`
**Escenario creado en:** `/tmp/lab-infra-helm-values`
**Tema:** **values jerárquicos** (precedencia de 4 niveles), validación con
**`values.schema.json`** y **secretos fuera del chart** (cifrados con
`ansible-vault` e inyectados al instalar).

> **Alcance.** Sólo crea el namespace `taskflow-helm-values`. Cleanup con
> `HELM_CLEANUP_CONFIRM=taskflow-helm-values`.

---

## 1. `values.schema.json`: el contrato de los values

`chart/values.schema.json` (fragmento):

```json
{
  "type": "object",
  "required": ["environment", "replicaCount", "image", "service", "credentials"],
  "additionalProperties": false,
  "properties": {
    "environment": { "type": "string", "enum": ["dev", "staging", "prod"] },
    "replicaCount": { "type": "integer", "minimum": 1, "maximum": 10 },
    "credentials": {
      "type": "object",
      "required": ["username", "password"],
      "properties": {
        "password": { "type": "string", "minLength": 8 }
      }
    }
  }
}
```

Helm valida los values contra este JSON Schema **antes de renderizar**, tanto en
`helm lint`/`helm template` como en `install`/`upgrade`.

Rechazos reales observados:

```bash
helm template demo chart/ --set replicaCount=99
# Error: values don't meet the specifications of the schema(s)...
# - at '/replicaCount': maximum: got 99, want 10

helm template demo chart/ --set replicaCount=abc
# Error: ... - at '/replicaCount': Invalid type. Expected: integer, given: string

helm template demo chart/ --set environment=qa
# Error: ... - at '/environment': value must be one of 'dev', 'staging', 'prod'

helm template demo chart/ --set inventado=true
# Error: ... - at '': additional properties 'inventado' not allowed
```

| Clave del esquema | Qué previene |
|---|---|
| `required` | Olvidarte de un value obligatorio |
| `enum` | Un entorno inexistente (`qa`, `testing`…) |
| `minimum` / `maximum` | `replicaCount: 0` (apagar prod) o `999` (fundir la cuenta) |
| `additionalProperties: false` | Typos silenciosos: `replicaCounts`, `replica_count` |
| `minLength` | Un password vacío pasando como válido |

> **`additionalProperties: false` es el chequeo más valioso.** Sin él, un typo
> en un value **no da error**: Helm lo ignora en silencio y la app usa el
> default. Con él, `helm upgrade` falla en CI antes de tocar el cluster.

---

## 2. Precedencia de values: 4 niveles

Orden real (menor → mayor prioridad):

```text
1. chart/values.yaml          (defaults del chart)
2. -f env/dev.yaml            (base por entorno)
3. -f env/prod.yaml           (entorno específico; el ÚLTIMO -f gana)
4. --set / --set-string       (CLI: máxima prioridad)
```

Verificación real:

```bash
helm template demo chart/ -f env/dev.yaml -f env/prod.yaml --set replicaCount=5 \
  | grep -E 'replicas:|entorno:|image:'
```

```text
    entorno: prod
  replicas: 5
          image: "nginx:1.27-alpine"
```

Desglose:

| Valor | Origen ganador | Por qué |
|---|---|---|
| `replicaCount: 5` | `--set` | La CLI siempre gana |
| `environment: prod` | `env/prod.yaml` | Es el último `-f` |
| `image.tag: 1.27-alpine` | `env/prod.yaml` | `dev.yaml` sólo define `1.25` |
| `service.port: 8080` | `env/prod.yaml` | `dev.yaml` no lo toca |

Sin `--set`:

```bash
helm template demo chart/ -f env/dev.yaml -f env/prod.yaml | grep 'replicas:'
#   replicas: 3        ← lo que dice prod.yaml
```

> **Los `-f` se mergean, no se reemplazan.** Sólo las claves presentes en el
> archivo posterior sobreescriben. `dev.yaml` + `prod.yaml` combina ambos.
> **`--set` no mergea mapas completos:** `--set image={repository=x,tag=y}`
> reemplaza el objeto `image` entero. Para mergear, usá `-f`.

---

## 3. Secretos: nunca dentro del chart

El patrón del lab:

```text
chart/values.yaml          → credentials.password: "placeholder-no-real"
env/secret.yaml            → CIFRADO con ansible-vault ($ANSIBLE_VAULT;1.1;...)
.gitignore                 → env/secret.yaml y .vault-password-file
```

El template usa `required` para no aceptar un valor vacío:

```yaml
stringData:
  APP_PASSWORD: {{ required "credentials.password es obligatorio (...)" .Values.credentials.password | quote }}
```

Flujo de instalación:

```bash
# 1) Descifrar a un temporal FUERA del repo
ansible-vault view --vault-password-file .vault-password-file env/secret.yaml \
  > /tmp/secret.yaml

# 2) Inyectar como un -f más (gana sobre values.yaml)
helm install demo chart/ -n taskflow-helm-values --create-namespace \
  -f env/prod.yaml -f /tmp/secret.yaml

# 3) Borrar el temporal
rm -f /tmp/secret.yaml
```

Verificación:

```bash
kubectl get secret demo-taskflow-values-creds -n taskflow-helm-values \
  -o jsonpath='{.data.APP_PASSWORD}' | base64 -d | wc -c     # ≥ 8
```

### ⚠️ La trampa que encontramos: `helm get values` filtra el secreto

```bash
helm get values demo -n taskflow-helm-values
```

```yaml
USER-SUPPLIED VALUES:
credentials:
  password: demo-app-pass-2026      # ← EN CLARO
```

`helm get values` devuelve **los values aportados por el usuario sin cifrar**,
porque los guarda en el Secret del release (base64, no cifrado). Por eso:

| Riesgo | Mitigación |
|---|---|
| `helm get values` imprime el password | RBAC: restringir `get secrets` y `helm get values` |
| El Secret del release es base64 | Cifrado en reposo (etcd encryption) + RBAC |
| `helm history`/`get manifest` también exponen | Auditar quién puede leer Secrets |
| `--set password=...` queda en el historial del shell | Usar `-f` con archivo temporal o `--set-file` |

En el `.answers.sh` **redactamos** la salida antes de guardarla en el escenario:

```bash
helm get values demo -n "$NS" | sed -E 's/(password:).*/\1 <REDACTADO>/' > log
```

> **Lección:** Helm **no es un gestor de secretos**. Guarda los values en el
> Secret del release. Si el value es sensible, usá Sealed Secrets, SOPS o
> External Secrets, y no lo pases nunca por `--set`.

---

## 4. Validación con las respuestas

```bash
bash scripts/08_helm_gitops/03_lab_helm_values_schema_y_secretos.sh
REQUIRE_HELM=1 \
  bash soluciones/08_helm_gitops/03_lab_helm_values_schema_y_secretos.answers.sh
```

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, helm, kubectl, ansible-vault, cluster |
| 1 | Esquema JSON válido; `required`, `enum`, min/max, `additionalProperties:false`; lint OK; rechaza rango, tipo, enum y propiedad desconocida |
| 2 | Precedencia: `--set` > `prod.yaml` > `dev.yaml` > `values.yaml` |
| 3 | Secreto cifrado, ausente en claro en chart y env, ignorado por git, `required` presente |
| 4 | Install con secreto descifrado; Secret con la credencial, `entorno=prod`, 3 réplicas |
| 5 | `helm get values` (redactado), sin secreto en claro en logs, monitoring intacto |

Corridas verificadas: 2 seguidas + ciclo frío + tras cleanup.

---

## 5. Limpieza

```bash
bash cleanup/08_helm_gitops/03_lab_helm_values_schema_y_secretos.cleanup.sh
```

- **Sin token:** desinstala el release (y con él el Secret con la credencial) y
  preserva el namespace.
- **Con `HELM_CLEANUP_CONFIRM=taskflow-helm-values`:** borra namespace y
  directorio (incluye el secreto cifrado y la contraseña del vault).
- Idempotente; con marca ajena **se niega** (probado).

---

## 6. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `values don't meet the specifications` | Value fuera de esquema | Leer el `at '/ruta': ...` del error |
| `additional properties 'x' not allowed` | Typo en un value | Corregir el nombre; el esquema lo detectó |
| `credentials.password es obligatorio` | Falta inyectar el secreto | `-f` con el archivo descifrado |
| `helm lint` falla con los defaults | El default no cumple el esquema | Poner un placeholder válido (como el lab) |
| El secreto aparece en `helm get values` | Helm guarda los user-supplied values | Redactar en logs + RBAC; usar gestor de secretos |
| El secreto aparece en `ps` | `--set password=...` | Usar `-f`/`--set-file` |
| `-f` no sobreescribe lo esperado | Orden de los `-f` | El **último** `-f` gana |
