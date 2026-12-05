# Solución — `02_lab_vault_sellado_desellado_rekey.sh`

**Script generador:** `scripts/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.sh`
**Escenario creado en:** `/tmp/lab-infra-vault-seal`
**Tema:** la **barrier** de Vault: qué se cierra al sellar, cómo se abre con
Shamir, cómo se **rotan** las llaves (rekey) y cómo evitar el desellado manual
con **auto-unseal** `transit`.

> **Alcance.** Dos procesos locales: `core` en `127.0.0.1:8200` (Shamir 5/3) y
> `edge` en `127.0.0.1:8210` (arranca sin mecanismo de sellado). No toca el
> cluster ni Docker.
> Cleanup con `VAULT_CLEANUP_CONFIRM=taskflow-vault-seal`.

---

## 1. La barrier: la única puerta a los datos

Todo lo que Vault guarda —secretos, políticas, configuración de motores— está
cifrado en disco con la **master key**. Esa master key vive cifrada en el
storage y sólo se descifra en memoria cuando el Vault está **desellado**.

```text
   API / CLI
      │  (sellado: 503 a todo, incluso con root token)
      ▼
  ┌───────────┐
  │  barrier  │  ← se abre al reunir el threshold de unseal keys
  └───────────┘
      │
      ▼
   storage (file)   ← en reposo: cifrado con la master key
```

Del lab 01 ya conocemos el ciclo `init` → `unseal`. El lab 02 lo desarma pieza
por pieza: **demuestra** que un Vault sellado no entrega nada, que el desellado
avanza share por share, y que rotar las llaves invalida las viejas.

| Estado | `sealed` | HTTP de `/v1/sys/health` | Se lee un secreto |
|---|---|---|---|
| Sin inicializar | `true` | `501` | ❌ |
| Inicializado, sellado | `true` | **`503`** | ❌ (ni con root token) |
| Desellado, activo | `false` | `200` | ✅ |
| Desellado, standby | `false` | `429` | ✅ (redirige al activo) |

> **La barrier no es un login.** Un token válido no alcanza si la barrier está
> cerrada: sin master key en memoria no hay forma de descifrar el storage. El
> `root token` sirve una vez desellado, no antes.

---

## 2. Desellado incremental: el progreso es público

Cada `PUT /v1/sys/unseal` con una share responde cuánto falta. El contador
`progress` **no** requiere token (cualquiera puede ver en qué va el desellado;
por eso importa el HTTPS real).

```bash
printf '{"key":"%s"}' "$SHARE" > /tmp/k.json
curl -s -X PUT -H 'Content-Type: application/json' \
  --data @/tmp/k.json http://127.0.0.1:8200/v1/sys/unseal
```

```text
sealed=True  progress=1/5    ← share 1
sealed=True  progress=1/5    ← la MISMA share otra vez: NO suma
sealed=True  progress=2/5    ← share 2 (distinta)
sealed=False progress=0/5    ← share 3: abrió la barrier
```

> **Una share repetida no cuenta dos veces.** Shamir identifica cada share por
> su contenido: repetirla no acerca al threshold. Es la defensa contra "tengo
> la misma llave guardada en dos lugares". El progreso vuelve a `0` al abrir.

Cualquier **subconjunto** de tamaño `threshold` sirve: `{1,2,3}`, `{3,4,1}`,
`{5,3,2}`... El lab lo prueba con un segundo conjunto distinto y con un caso
negativo de sólo 2 shares (`sealed=True`, threshold=3).

---

## 3. REKEY: rotar las llaves sin perder los datos

Un rekey **no** re-cifra el storage: genera una master key nueva, la cifra con
las shares nuevas y deja la anterior protegida por el threshold **viejo**. El
resultado son shares nuevas; las viejas dejan de abrir.

```bash
# 1) iniciar: el server pide `required` llaves VIEJAS
vault operator rekey -init -key-shares=5 -key-threshold=3 -format=json \
  > state/rekey-init.json

# 2) aportar el threshold de llaves VIEJAS (por API: no van en argv)
# 3) la respuesta final trae las 5 shares NUEVAS -> reemplazar en init.json
```

| Detalle | Comportamiento observado |
|---|---|
| Cancelar a medias | `DELETE /v1/sys/rekey/init` **con `nonce` en el body** |
| Llaves viejas después del rekey | Se aceptan al enviarlas, pero al llegar al threshold falla `message authentication failed` |
| Efecto secundario del intento viejo | **Resetea el progreso de desellado a `0`** |
| Root token | Se **conserva**: no se rota con el rekey |
| Shares/threshold | Quedan en la nueva config (5/3 si así se pidió) |

> **Un llave vieja no se rechaza al instante.** El server la toma como válida
> (tiene el formato correcto) y recién al completar el threshold descubre que no
> descifra la master key nueva. Por eso hay que **gastar el intento completo**
> antes de probar las llaves nuevas: el intento fallido deja el progreso en 0.

---

## 4. Auto-unseal con `seal "transit"`

El problema real: sin auto-unseal, **cada reinicio nace sellado** y alguien
tiene que reunir el threshold a mano. La solución es delegar la llave de
desellado a **otro** Vault (el *core*), usando su motor `transit` como KMS.

```hcl
# edge.hcl
seal "transit" {
  address         = "http://127.0.0.1:8200"
  token           = "<token de política acotada>"   # NUNCA el root token
  key_name        = "autounseal"
  mount_path      = "transit/"
  disable_renewal = "true"
}
```

En el core, la política mínima que el edge necesita:

```hcl
path "transit/encrypt/autounseal" { capabilities = ["update"] }
path "transit/decrypt/autounseal" { capabilities = ["update"] }
path "sys/license/status"         { capabilities = ["read"] }
```

### Cuatro consecuencias que el lab verifica

| Hecho | Por qué |
|---|---|
| El edge se inicializa con **recovery keys**, no unseal keys | La master key la custodia el proveedor de sellado |
| `secret_shares` en el init devuelve `400` | "not applicable to seal type transit": no hay shares que partir |
| El edge arranca **desellado** y sobrevive un reinicio | Ese es el objetivo: nadie aporta llaves |
| Si el core está caído, el edge **no arranca** | Es la dependencia real: sin KMS no hay llave |

> **El trade-off del auto-unseal:** cambia "reunir el threshold" por "depender
> del KMS". Si el proveedor no responde, el Vault no sube. Por eso en producción
> el proveedor (KMS/transit) va con HA y SLA propio.

### Recovery vs unseal keys

```json
{
  "keys": [],
  "keys_base64": [],
  "recovery_keys": ["...", "...", "..."],
  "recovery_keys_base64": ["...", "...", "..."],
  "root_token": "..."
}
```

Las `keys` vienen **listas vacías**: no existen unseal keys. Las `recovery` se
usan para operaciones de emergencia (`generate-root`, rekey de recovery), no
para desellar.

---

## 5. Endurecer el token del edge

El error típico de laboratorio es pasar el **root token** del core al `seal`.
Es una escalada: quien lea `edge.hcl` obtiene root sobre el core. El lab crea
un token hijo con `no_parent: true` y sólo la política `autounseal`, y verifica
los dos lados:

```bash
# puede cifrar (200)
curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $AUTOTOK" \
  -X POST --data '{"plaintext":"dGVzdA=="}' \
  http://127.0.0.1:8200/v1/transit/encrypt/autounseal
# 200

# NO puede leer secretos (403)
curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $AUTOTOK" \
  http://127.0.0.1:8200/v1/secret/data/demo
# 403
```

---

## 6. Flujo del escenario (observado)

```text
Paso 0   escenario + toolchain; restaura el edge a Shamir si quedó en transit
Paso 1   sella el core: health 503, root token no lee, cuerpo sin el secreto
Paso 2   desellado 1/5 → 2/5 → 3/5; share repetida no suma
Paso 3   otro subconjunto (4,3,1) desella; con 2 shares sigue sellado
Paso 4   rekey 5/3 → 5/3: viejas fallan (auth), nuevas desellan
Paso 5   auto-unseal transit en el edge: recovery keys, reinicio, core caído
Paso 6   guardas: root token sólo en core-init.json, init en 0600
```

Salida real (resumen):

```text
OK: tras sellar, /v1/sys/health reporta sealed=true
OK: el health de un Vault sellado devuelve HTTP 503
OK: con el root token, leer un secreto sellado FALLA
OK: la MISMA share repetida NO suma progreso
OK: las shares 4, 3 y 1 también desellan
OK: el threshold de llaves VIEJAS falla con auth failure
OK: init.json actualizado con las 5 llaves nuevas (root token se conserva)
OK: el init del edge devuelve 3 RECOVERY keys y ningún unseal key
OK: sin el core, el edge no logra arrancar
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

---

## 7. Validación con las respuestas

```bash
bash scripts/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.sh
bash soluciones/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.answers.sh
```

| Paso | Verificación |
|---|---|
| 0 | Escenario, binario, marca de propiedad, `core-init.json` en `0600` |
| 1 | Sellado: `sealed=true`, `503`, lectura con root token falla, sin fuga del secreto |
| 2 | Progreso 1→2→3, share repetida no suma, `status` 5/3 |
| 3 | Subconjunto alternativo desella; umbral insuficiente no |
| 4 | Rekey pide viejas, completa, nuevas sirven, viejas fallan y resetean progreso |
| 5 | Edge con `seal transit`: rechaza `secret_shares`, 3 recovery keys, arranca solo, sobrevive reinicio, falla sin core |
| 6 | Root token sólo en `core-init.json`; init `0600`; `.gitignore` |

```text
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON
```

Verificado en 8 corridas consecutivas (con rekey previo, sin él y tras regenerar
el escenario). `AUTOLAB=0` omite el paso 5 para iterar rápido sin el edge.

> **Re-ejecutabilidad.** El script detecta un `rekey` pendiente y lo **cancela**
> antes de empezar; restaura el edge a Shamir si la corrida anterior lo dejó con
> auto-unseal; y si `init.json` no abre el storage (llaves rotadas o `data/`
> cambiado) regenera el escenario. El rekey siempre vuelve a 5/3 para que las
> corridas sean repetibles.

---

## 8. Limpieza

```bash
bash cleanup/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.cleanup.sh
# detiene core y edge; preserva el directorio

VAULT_CLEANUP_CONFIRM=taskflow-vault-seal \
  bash cleanup/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.cleanup.sh
# detiene + borra /tmp/lab-infra-vault-seal (llaves, token, data, binario)
```

- Cada PID se valida contra `/proc/<pid>/cmdline`: sólo mata un `vault server`
  con **la config de este lab**.
- Respeta la marca `.taskflow-lab-owner`: si el directorio es de otro lab, **se
  niega a borrar**.
- Si un `core.pid` apunta a un proceso ajeno, avisa y **no lo mata**.
- Nunca usa `SIGKILL` automáticamente.

---

## 9. Errores comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `Vault is already initialized` al regenerar | Un core viejo sigue ocupando 8200 | Correr el cleanup; verificar con `ss -ltnp \| grep 8200` |
| Health `503` y la lectura falla con todo "correcto" | La barrier está **cerrada**: es el diseño | Desellar con el threshold |
| `message authentication failed` al desellar | Se usan llaves **viejas** tras un rekey | Usar las shares nuevas de `init.json` |
| El progreso queda en `0` tras un intento | El intento fallido resetea el contador | Reintentar con llaves válidas |
| `secret_shares` devuelve `400` en el edge | Con auto-unseal sólo hay `recovery_shares` | Inicializar con recovery |
| El edge no arranca | El core (proveedor transit) está caído | Levantar el core primero |
| El token del edge puede leer secretos | Se usó el root token del core | Token hijo con política `autounseal` |
| `rekey` "en curso" infinito | Nonce perdido de una corrida anterior | `DELETE /v1/sys/rekey/init` con el `nonce` en el body |
| Los datos no sobreviven al regenerar | `data/` del core cambió sin tocar `init.json` | El script detecta la incoherencia y regenera |

---

## 10. Para producción (lo que el lab **no** hace)

| Lab | Producción |
|---|---|
| `storage "file"` | `storage "raft"` con 3–5 nodos (HA) |
| `tls_disable = true` en loopback | TLS real; el `progress` del desellado es público |
| Unseal keys en `core-init.json` | KMS/auto-unseal o shares repartidas con PGP |
| Bajar el core a mano | KMS con HA y SLA; el edge depende de él |
| Rekey manual 5/3 | Rekey programado + `generate-root` ensayado |
