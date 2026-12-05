# Solución — `03_lab_external_secrets_vault.sh`

**Script generador:** `scripts/09_hashicorp_vault/03_lab_external_secrets_vault.sh`
**Escenario creado en:** `/tmp/lab-infra-vault-eso`
**Tema:** llevar secretos de Vault a Kubernetes con **External Secrets
Operator** (ESO), sin copiar credenciales a mano ni versionar `Secret`s en git.

> **Alcance.** Todo ocurre en el clúster k3d `tf-lab`. Crea tres namespaces
> (`taskflow-vault`, `taskflow-eso`, `taskflow-eso-app`), dos releases de Helm
> (Vault y ESO) y un token acotado. No toca `monitoring`, `kube-system` ni otros
> labs.
> Cleanup con `VAULT_CLEANUP_CONFIRM=taskflow-vault-eso`.

---

## 1. El problema que resuelve ESO

Los `Secret` de Kubernetes son **base64, no cifrado**: quien lea el objeto o el
etcd los ve en claro. Y si el `Secret` vive en git, la credencial queda en el
historial para siempre.

ESO invierte el flujo: en git va **qué** leer (`ExternalSecret`), y el operador
**materializa** el `Secret` en el clúster leyendo la fuente real (Vault).

```text
   git (sin secretos)                clúster
   ┌──────────────────┐        ┌─────────────────────────┐
   │ ExternalSecret   │───────▶│ ESO controller          │
   │  key: app/config │        │   │                     │
   │  property: pass  │        │   ▼  lee por API        │
   └──────────────────┘        │ Vault (secret/data/...) │
                               │   │                     │
   ┌──────────────────┐        │   ▼  escribe            │
   │ SecretStore      │───────▶│ Secret app-secret       │
   │  (cómo conectar) │        └─────────────────────────┘
   └──────────────────┘
```

| Objeto | Rol | Va en git |
|---|---|---|
| `SecretStore` | **Cómo** conectar con Vault (URL, path, auth) | ✅ |
| `ExternalSecret` | **Qué** leer y en qué `Secret` escribirlo | ✅ |
| `Secret` (destino) | El valor materializado | ❌ (lo crea el operador) |

> **La distinción clave:** `SecretStore` es el "driver", `ExternalSecret` es la
> "consulta". Un `SecretStore` se reutiliza para muchos `ExternalSecret`.

---

## 2. El token: mínimo privilegio, nunca root

El generador crea una política `app-reader` y un token hijo acotado:

```hcl
# Lo MÍNIMO que ESO necesita: leer los datos y la metadata de su path.
path "secret/data/app/*"     { capabilities = ["read"] }
path "secret/metadata/app/*" { capabilities = ["read"] }
```

La autoprueba del generador confirma los tres lados:

```text
autoprueba: read=200  write=403  sys/mounts=403
```

> **Por qué `metadata/`:** en `kv-v2` la lectura de datos va por `secret/data/`,
> pero listar o resolver versiones usa `secret/metadata/`. Sin ese path, algunas
> operaciones dan `403` con una política que "parece" correcta.

### El bug que costó una corrida: el `\n` del token

El token se guarda en `state/app-token` y se carga en un `Secret` de k8s. La
primera versión lo escribía con `print()` de Python, que agrega un salto de
línea. ESO lo rechazaba:

```text
could not validate provider: invalid vault credentials:
configured Vault token contains non-printable characters and cannot be used
```

El archivo tenía **96 bytes** y el token **95**. La solución es escribir sin
salto:

```python
sys.stdout.write(json.load(open("state/.t.json"))["auth"]["client_token"])
```

> **Lección transferible:** cuando un token viaja como archivo y lo consume otro
> programa, el `\n` final es un bug silencioso. `curl` lo tolera; un cliente
> estricto como ESO, no. Verificá con `wc -c` y `od -c`.

---

## 3. `SecretStore`: el vínculo

```yaml
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: vault-backend
  namespace: taskflow-eso-app
spec:
  provider:
    vault:
      server: http://vault.taskflow-vault.svc.cluster.local:8200
      path: secret          # ← el mount, NO el path completo
      version: v2           # ← obligatorio para kv-v2
      auth:
        tokenSecretRef:
          name: vault-token
          key: token
```

| Campo | Error típico |
|---|---|
| `path: secret` | Poner `secret/data` duplica el prefijo y da 404 |
| `version: v2` | Omitirlo hace que ESO lea `secret/app/config` (v1) y dé 404 |
| `server` con `.svc.cluster.local` | Usar `127.0.0.1` no funciona desde un pod |

Cuando el `SecretStore` está bien, `kubectl get secretstore` muestra
`STATUS=Valid, READY=True`. Si falla, el `describe` y los logs del controller
dan el motivo exacto.

---

## 4. `ExternalSecret`: la consulta

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: app-config
  namespace: taskflow-eso-app
spec:
  refreshInterval: 30s
  secretStoreRef:
    name: vault-backend
    kind: SecretStore
  target:
    name: app-secret
    creationPolicy: Owner
  data:
    - secretKey: APP_USERNAME
      remoteRef: { key: app/config, property: username }
    - secretKey: APP_PASSWORD
      remoteRef: { key: app/config, property: password }
```

| Pieza | Qué controla |
|---|---|
| `refreshInterval` | Cada cuánto re-lee Vault (la rotación se vuelve automática) |
| `target.name` | Nombre del `Secret` de k8s que se crea |
| `creationPolicy: Owner` | El `Secret` se borra si se borra el `ExternalSecret` |
| `creationPolicy: Orphan` | El `Secret` **sobrevive** al `ExternalSecret` |
| `remoteRef.property` | Qué clave del JSON de Vault tomar |

> **`data` vs `dataFrom`:** `data` mapea clave por clave (explícito y
> recomendado). `dataFrom` trae **todas** las claves de un path de golpe: cómodo,
> pero cualquier secreto nuevo en Vault aparece en el `Secret` sin que nadie lo
> revise.

---

## 5. Rotación: el valor cambia solo

El generador escribe `app/config` y el `ExternalSecret` tiene `refreshInterval`.
Al cambiar el password en Vault, el `Secret` de k8s se actualiza **sin
intervención**:

```text
t=0    Vault: password=viejo      Secret: APP_PASSWORD=viejo
t=+10s Vault: password=nuevo  →   Secret: APP_PASSWORD=nuevo
```

> **Esto es lo que hace que ESO valga la pena.** Sin `refreshInterval` (o con un
> valor enorme), la rotación en Vault no llega nunca al pod y quedás con dos
> verdades distintas. El costo es que cada refresh es una lectura a Vault: elegí
> el intervalo según cuánto tolerás de desfase.

---

## 6. Fallas: qué pasa cuando Vault no responde

El lab prueba los dos modos de falla y el comportamiento **seguro**:

| Falla | Efecto | El `Secret` previo |
|---|---|---|
| Token inválido | `SecretStore Ready=False` (`InvalidProviderConfig`) | **Sobrevive** con el último valor |
| Vault sellado | `ExternalSecret Ready=False` (`SecretSyncedError`) | **Sobrevive** con el último valor |

```text
OK: con token inválido el ExternalSecret pasa a Ready=False
OK: el Secret app-secret NO se borró al fallar el sync
OK: el Secret conserva el último valor bueno
OK: con el Vault sellado el ExternalSecret falla
```

> **Por qué es seguro:** el operador no borra el `Secret` cuando el sync falla.
> Un pod que ya arrancó sigue con su credencial; uno nuevo falla. Es
> *fail-closed* para lo nuevo y *fail-safe* para lo que corre. Si el diseño
> necesita lo contrario, hay que agregar alertas sobre `Ready=False`.

---

## 7. BONUS: `ClusterSecretStore` y `Orphan`

```yaml
kind: ClusterSecretStore
spec:
  conditions:                       # ← quién puede usarlo
    - namespaceSelector:
        matchLabels:
          taskflow.io/lab-owner: 03_lab_external_secrets_vault
  provider:
    vault:
      auth:
        tokenSecretRef:
          name: vault-token
          namespace: taskflow-vault   # ← el token vive en otro ns
          key: token
```

- **`ClusterSecretStore`** es cluster-scoped: un solo objeto sirve a muchos
  namespaces. Como no tiene namespace propio, el `tokenSecretRef` **debe**
  indicar `namespace`.
- **`conditions.namespaceSelector`** limita qué namespaces pueden usarlo: sin
  eso, cualquier namespace con permiso para crear un `ExternalSecret` podría
  leer el secreto. Es la diferencia entre "cómodo" y "seguro".
- **`creationPolicy: Orphan`**: al borrar el `ExternalSecret`, el `Secret` queda.
  Útil para migraciones; peligroso si esperabas que se limpiara.

---

## 8. Flujo del escenario

```text
Paso 0  escenario, toolchain, vault-0 Ready, ESO Available, port-forward
Paso 1  token acotado: lee app/ (200), no escribe (403), no ve sys/ (403)
Paso 2  token en un Secret de k8s, desde archivo
Paso 3  SecretStore Ready=True
Paso 4  ExternalSecret → Secret con los valores reales de Vault
Paso 5  rotación en Vault → el Secret se actualiza solo
Paso 6  token inválido → Ready=False, el Secret sobrevive
Paso 7  Vault sellado → falla el sync, el Secret sobrevive; se desella
Paso 8  BONUS ClusterSecretStore + Orphan
Paso 9  guardas: root token fuera del ExternalSecret, token en 0600
```

---

## 9. Validación con las respuestas

```bash
bash scripts/09_hashicorp_vault/03_lab_external_secrets_vault.sh
bash soluciones/09_hashicorp_vault/03_lab_external_secrets_vault.answers.sh
```

| Paso | Verificación |
|---|---|
| 0 | `vault-0` Ready, ESO Available, port-forward, sin objetos previos |
| 1 | Token: read 200, write 403, `sys/mounts` 403 |
| 2 | El `Secret` contiene exactamente el token (sin `\n`) |
| 3 | `SecretStore` `Ready=True` |
| 4 | `Secret` creado y valores idénticos a Vault; `Ready=True` |
| 5 | Rotación propagada; valor original restaurado |
| 6 | Token inválido → `Ready=False`, `Secret` intacto |
| 7 | Vault sellado → sync falla, `Secret` intacto, se desella al final |
| 8 | `ClusterSecretStore` funciona; `Orphan` sobrevive al borrado |
| 9 | Root token no aparece en el `ExternalSecret`; token en `0600` |

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

> **Re-ejecutable.** Las respuestas limpian `ExternalSecret`, stores y `Secret`
> al empezar y al terminar, restauran el password original tras la prueba de
> rotación y desellan el Vault si lo sellaron. Vault y ESO **no** se reinstalan.

---

## 10. Limpieza

```bash
bash cleanup/09_hashicorp_vault/03_lab_external_secrets_vault.cleanup.sh
# muestra qué eliminaría; no toca el cluster

VAULT_CLEANUP_CONFIRM=taskflow-vault-eso \
  bash cleanup/09_hashicorp_vault/03_lab_external_secrets_vault.cleanup.sh
```

**El orden importa:**

1. `ExternalSecret` **primero**. Tienen finalizers de ESO; si desinstalás el
   operador antes, nadie los limpia y los namespaces quedan en `Terminating`.
2. `SecretStore` / `ClusterSecretStore`.
3. Desinstalar ESO y **borrar los CRDs** (son cluster-scoped y sobreviven al
   `helm uninstall`).
4. Desinstalar Vault y borrar su PVC (el `helm uninstall` no lo toca).
5. Borrar los namespaces **sólo si llevan la marca** `taskflow.io/lab-owner`.
6. Borrar `/tmp/lab-infra-vault-eso` (unseal key, root token, token de la app).

---

## 11. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `configured Vault token contains non-printable characters` | `\n` al final del token | Escribir sin salto (`sys.stdout.write`) |
| `SecretStore` `InvalidProviderConfig` sin más detalle | Mirar los logs del controller | `kubectl logs -n taskflow-eso deploy/external-secrets` |
| `404` al leer un secreto que existe | `path: secret/data` en vez de `secret` | Usar el mount (`secret`) + `version: v2` |
| `SecretStore` no llega a `Ready` | Vault sellado o DNS del Service | `curl` al Service desde un pod de prueba |
| Namespace colgado en `Terminating` | Se desinstaló ESO antes de borrar los `ExternalSecret` | Reinstalar ESO, borrar los `ExternalSecret`, reintentar |
| `Secret` viejo con valor incorrecto | `refreshInterval` muy alto | Forzar sync con un annotation o bajar el intervalo |
| `pod/vault-0` nunca llega a `Ready` en el generador | El readinessProbe es `vault status` (falla sellado) | Esperar `containerStatuses[0].started`, no `condition=Ready` |
| `KeyError: 'unseal_keys_b64'` al desellar | La API de init devuelve `keys_base64` (el CLI, `unseal_keys_b64`) | Leer `keys_base64` cuando el init fue por `curl` |

---

## 12. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| `tokenSecretRef` (token estático) | Kubernetes auth (`serviceAccountRef`): ESO se autentica con su SA |
| `tls_disable = true` | TLS real entre ESO y Vault |
| Vault standalone con `file` | Vault HA con Raft + auto-unseal por KMS |
| Sin `conditions` en `ClusterSecretStore` | `namespaceSelector` acotado + RBAC |
| Un solo path `app/` | Paths por equipo/servicio y políticas separadas |
| `refreshInterval: 10s` | Según criticidad; con alertas sobre `Ready=False` |
