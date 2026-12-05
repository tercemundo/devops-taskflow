# Solución — `01_lab_vault_configuracion_servidor.sh`

**Script generador:** `scripts/09_hashicorp_vault/01_lab_vault_configuracion_servidor.sh`
**Escenario creado en:** `/tmp/lab-infra-vault`
**Tema:** levantar y **configurar** un servidor HashiCorp Vault real: `config.hcl`,
`init`, `unseal`, motores de secretos y versionado.

> **Alcance.** Todo ocurre en un proceso local (`127.0.0.1:8200`) y en
> `/tmp/lab-infra-vault`. No toca el cluster ni Docker.
> Cleanup con `VAULT_CLEANUP_CONFIRM=taskflow-vault`.

---

## 1. Qué es Vault (y qué no)

Vault es un **servidor de secretos**: guarda credenciales cifradas, las entrega
sólo a quien se autentica y **audita cada acceso**. No es un ConfigMap de
Kubernetes ni un `.env`: la diferencia es que **todo está cifrado en reposo** con
una clave maestra que vos controlás (las *unseal keys*).

```text
        ┌──────────────────────────────────────────┐
        │ Vault                                     │
   API ─┤  auth methods → políticas → secretos      │
        │       ▲                                   │
        │       │ todo cifrado con la master key    │
        │  barrier  ← se abre con el threshold       │
        │  storage (file / raft / Consul)           │
        └──────────────────────────────────────────┘
```

### Los tres conceptos que ordenan todo

| Concepto | Qué es | Dónde aparece |
|---|---|---|
| **Seal / unseal** | La *barrier* (barrera criptográfica) que cifra todo el storage | `vault status` → `Sealed` |
| **Unseal keys** | Las llaves Shamir que juntas abren la barrier | `init.json` (5 shares, threshold 3) |
| **Root token** | Token con política `root`: poder absoluto | `init.json` |

---

## 2. `config.hcl` línea por línea

```hcl
ui = false                    # sin UI web: este lab usa API/CLI
disable_mlock = true          # sin capability IPC_LOCK (contenedor/lab)

storage "file" {
  path = "/tmp/lab-infra-vault/data"
}

listener "tcp" {
  address     = "127.0.0.1:8200"
  tls_disable = true          # ⚠️ sólo lab: sin TLS el token viaja en claro
}

api_addr     = "http://127.0.0.1:8200"
cluster_addr = "http://127.0.0.1:8201"

telemetry {
  prometheus_retention_time = "30s"
  disable_hostname          = true
}
```

| Clave | Por qué importa | En producción |
|---|---|---|
| `storage "file"` | Single-node, sin HA | `storage "raft"` con 3–5 nodos |
| `disable_mlock` | Vault con mlock necesita `IPC_LOCK`; sin él **no arranca** | `false` + capability |
| `tls_disable = true` | Todo en claro: aceptable sólo en loopback | `false` + certificados válidos |
| `api_addr` | Qué URL publica Vault en sus respuestas | La URL externa real |
| `cluster_addr` | Tráfico entre nodos (sólo HA) | Puerto 8201 entre nodos |
| `telemetry` | Expone `/v1/sys/metrics` para Prometheus | Con retención mayor |

> **Error clásico:** arrancar sin `disable_mlock` en un contenedor sin
> privilegios y ver:
> `Error initializing listener of type tcp: ... mlock is not supported`.
> No es un problema de configuración de red: es la capability que falta.

### Verificar que el server está vivo

```bash
curl -s http://127.0.0.1:8200/v1/sys/health | python3 -m json.tool
```

```json
{
  "initialized": false,
  "sealed": true,
  "standby": true,
  "version": "2.2.2"
}
```

> **`/v1/sys/health` no requiere token y devuelve códigos HTTP con significado:**
> `200` activo y desellado · `429` standby · **`503` sellado** · `501` sin
> inicializar. Por eso `vault status` "falla" (exit 2) cuando está sellado: es
> información, no un error.

---

## 3. `operator init`: nace la master key

```bash
vault operator init -key-shares=5 -key-threshold=3 -format=json > init.json
chmod 600 init.json
```

**Una sola vez en la vida del Vault.** Repetirlo falla con
`Vault is already initialized`.

`init.json` contiene:

| Campo | Qué es |
|---|---|
| `unseal_keys_b64[]` | 5 llaves (3 necesarias) en base64 |
| `unseal_keys_hex[]` | Las mismas en hex |
| `root_token` | Token con política `root` |

> **El momento más peligroso de la vida de un Vault.** Si perdés el threshold de
> llaves, **los datos son irrecuperables**: no hay "reset de contraseña". Si se
> filtran, cualquiera abre la barrier. En producción: llaves a un KMS (auto-unseal)
> o repartidas entre personas con PGP, nunca en el mismo host que el storage.

### Shamir: cualquier subconjunto del threshold sirve

```bash
# 5 shares, threshold 3: {1,2,3}, {2,3,5}, {1,4,5}... todos abren.
```

El lab lo demuestra aportando `k0, k1, k2` y — como contraste — aportando `k0`
**dos veces**:

```text
sealed=True progress=1/5    ← k0
sealed=True progress=1/5    ← k0 otra vez: NO suma
sealed=True progress=2/5    ← k1
sealed=False progress=0/5   ← k2: abrió
```

> **Una llave repetida no cuenta dos veces.** Shamir identifica cada share: es
> la defensa contra "tengo la misma llave en dos lugares".

---

## 4. Desellado por API (y por qué no `vault operator unseal`)

```bash
printf '{"key":"%s"}' "$KEY" > /tmp/unseal.json
curl -s -X PUT -H 'Content-Type: application/json' \
  --data @/tmp/unseal.json http://127.0.0.1:8200/v1/sys/unseal
```

Tres razones para usar la API en un script:

| Problema del CLI | Consecuencia |
|---|---|
| `vault operator unseal "$KEY"` | La llave queda en `ps`/`/proc/<pid>/cmdline` |
| Piping (`echo "$KEY" \| vault operator unseal`) | **Falla sin tty**: `file descriptor 0 is not a terminal` |
| `VAULT_TOKEN` exportado | Queda en el entorno de todos los procesos hijos |

Con `--data @archivo` la llave no pasa por `argv`. Y el archivo se borra
inmediatamente.

> **Este fue un error real del desarrollo:** el desellado interactivo **no
> funciona** en scripts. La primera versión del lab fallaba con
> `An error occurred attempting to ask for an unseal key... file descriptor 0 is
> not a terminal`. La solución es la API.

---

## 5. Motores de secretos: `kv-v2`

```bash
vault secrets enable -path=secret -version=2 kv
vault secrets enable -path=app    -version=2 kv
```

Cada `-path` es un **motor independiente**, con su propio accessor y sus propios
datos: `secret/` y `app/` **no se ven entre sí** (el lab lo verifica).

### kv-v1 vs kv-v2

| | kv-v1 | kv-v2 |
|---|---|---|
| Versionado | ❌ | ✅ |
| Metadata separada | ❌ | ✅ (`secret/metadata/...`) |
| Borrado reversible | ❌ | ✅ (`delete` → `undelete`) |
| Ruta de datos | `secret/demo` | `secret/data/demo` |
| Ruta de metadata | — | `secret/metadata/demo` |

> **`kv-v2` mete `data/` y `metadata/` en el path real.** Con la CLI no se nota
> (`vault kv get secret/demo`), pero con `curl` o en una política ACL **sí**:
> `secret/data/demo` para leer, `secret/metadata/demo` para listar.
> Confundirlos es la causa #1 de `403` con políticas "correctas".

### Versionado, borrado y destrucción

```bash
vault kv put secret/demo password=demo-pass-2026      # versión 1
vault kv put secret/demo password=nueva-pass-2026     # versión 2
vault kv get -version=1 secret/demo                   # lee el histórico
```

| Comando | Qué hace | Reversible |
|---|---|---|
| `kv delete -versions=2` | *Soft delete*: `deletion_time` seteado, `data: null` | ✅ `kv undelete` |
| `kv destroy -versions=1` | Borra el contenido cifrado de esa versión | ❌ |
| `kv metadata delete` | Borra el secreto y **todo** su historial | ❌ |

```bash
vault kv delete -versions=2 secret/demo
vault kv get -format=json secret/demo
```

```json
{ "data": { "data": null,
            "metadata": { "deletion_time": "2026-12-05T06:09:25Z",
                          "destroyed": false, "version": 2 } } }
```

> **Ojo con el exit code:** en Vault 2.x el CLI devuelve **exit 0** al leer un
> secreto borrado con `-format=json` (y `data: null`). Un script que sólo mira
> `$?` **no detecta** un secreto borrado: hay que inspeccionar `data`/`deletion_time`.
> Ese fue un bug real de este `.answers.sh`, corregido leyendo la metadata.

---

## 6. Métricas y superficie de ataque

```bash
curl -s -H "X-Vault-Token: $VAULT_TOKEN" \
  'http://127.0.0.1:8200/v1/sys/metrics?format=prometheus' | grep '^vault_core_'
```

`vault_core_unsealed`, `vault_core_active`, contadores por ruta... Es lo que se
alerta en producción (`vault_core_unsealed == 0` durante > 1 min = incidente).

Y el control negativo del lab:

```bash
curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8200/v1/secret/data/demo
# 403     ← sin token no hay nada
```

> **Nunca pongas el root token en un `Secret` de Kubernetes sin necesidad.**
> Para cargar datos alcanza un token con una política acotada (el lab 03 lo usa).

---

## 7. Validación con las respuestas

```bash
bash scripts/09_hashicorp_vault/01_lab_vault_configuracion_servidor.sh
bash soluciones/09_hashicorp_vault/01_lab_vault_configuracion_servidor.answers.sh
```

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, binario, server vivo (lo levanta si hace falta) |
| 1 | `config.hcl` completo: storage, listener, api_addr, cluster_addr, telemetry; health responde |
| 2 | `init` 5/3, 5 llaves + root token, `init.json` en `0600` e ignorado por git |
| 3 | Desellado con 3 llaves distintas por API; llave repetida no suma; shares/threshold |
| 4 | Root token válido, `secret/` y `app/` como `kv-v2` con accessors distintos |
| 5 | Escritura, versión 2 visible, versión 1 legible, metadata separada |
| 6 | Aislamiento entre motores; `delete` (soft) → `undelete` → `destroy` (irreversible) |
| 7 | `/v1/sys/metrics`, `403` sin token, root token sólo en `init.json`, storage en `data/` |

Corridas verificadas: 3 consecutivas (una sobre Vault ya inicializado) + ciclo
frío + tras cleanup.

> **Re-ejecutabilidad:** si el Vault ya está inicializado, el script **reutiliza
> `init.json`** en vez de re-inicializar (imposible). Y resetea el secreto con
> `kv metadata delete` para que las versiones vuelvan a ser 1 y 2.

---

## 8. Limpieza

```bash
bash cleanup/09_hashicorp_vault/01_lab_vault_configuracion_servidor.cleanup.sh
# detiene el proceso, preserva el directorio

VAULT_CLEANUP_CONFIRM=taskflow-vault \
  bash cleanup/09_hashicorp_vault/01_lab_vault_configuracion_servidor.cleanup.sh
# detiene + borra /tmp/lab-infra-vault (llaves y secretos incluidos)
```

Antes de matar el proceso **verifica su identidad** (`/proc/<pid>/cmdline` debe
ser `vault server` con **nuestra** config): nunca mata un PID a ciegas.

> El binario de Vault queda cacheado en `/tmp/opencode/vault-cache` y verificado
> por SHA256: evita re-descargar 178 MB por corrida.

---

## 9. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `mlock is not supported` | Falta `IPC_LOCK` | `disable_mlock = true` |
| `Error initializing: ... address already in use` | Otro Vault en 8200 | Matar el previo o cambiar el puerto |
| `Vault is already initialized` | `init` dos veces | Reutilizar `init.json`; si se perdió, no hay recuperación |
| `file descriptor 0 is not a terminal` | `vault operator unseal` sin tty | Usar la API (`--data @archivo`) |
| `403` con política aparentemente correcta | `kv-v2` usa `data/` y `metadata/` | Ajustar `path "secret/data/..."` |
| `kv get` devuelve `data: null` y exit 0 | La versión está borrada (soft delete) | Revisar `deletion_time`; `kv undelete` |
| `permission denied` al leer con un token válido | Falta la capability en la ruta real | `vault token capabilities <ruta>` |
| Los datos desaparecen al reiniciar | Storage `file` mal apuntado / sin volumen | Verificar `storage.path` |
| `sealed` tras reiniciar el proceso | **Es el diseño**: sin auto-unseal, siempre arranca sellado | Desellar (lab 02) |
