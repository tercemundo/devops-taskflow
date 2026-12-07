# Módulo 09 — HashiCorp Vault y gestión de secretos

Tres laboratorios con **Vault real** (binario OSS 2.2.2, descargado y
verificado por SHA256) y **External Secrets Operator 2.15.0** sobre el cluster
k3d. La consigna del módulo: (1) cómo configurar Vault, (2) cómo sellar y
desellar, (3) cómo consumir Vault desde Kubernetes con External Secrets.

| # | Ejercicio | Tema | Escenario |
|---|---|---|---|
| 01 | `01_lab_vault_configuracion_servidor` | `config.hcl`, init Shamir 5/3, unseal por API, motores kv-v2, versionado | `/tmp/lab-infra-vault` (proceso local, puerto 8200) |
| 02 | `02_lab_vault_sellado_desellado_rekey` | barrier, desellado incremental, rekey, auto-unseal con transit | `/tmp/lab-infra-vault-seal` (DOS Vault locales, 8200 + 8210) |
| 03 | `03_lab_external_secrets_vault` | ESO: SecretStore, ExternalSecret, rotación, fallos, ClusterSecretStore | cluster k3d: `taskflow-vault`, `taskflow-eso`, `taskflow-eso-app` (+ `taskflow-eso-cross`) |

## Reglas del módulo

- **Nada de secretos en el repo.** `init.json`, `app-token` y claves se
  guardan con `0600` en el escenario y quedan en `.gitignore`; las respuestas
  nunca imprimen tokens, llaves ni passwords (sólo longitudes y resultados de
  comparaciones).
- **Desellado por API, nunca CLI en scripts**: `vault operator unseal` exige
  tty (`file descriptor 0 is not a terminal`) y en argv la llave queda en `ps`.
- **`vault status` sale con exit 2 sellado**: en scripts, `-format=json` con
  `|| true` y leer el campo `sealed`.
- **Cleanups con token**: `VAULT_CLEANUP_CONFIRM=taskflow-vault` (lab 01),
  `taskflow-vault-seal` (lab 02), `taskflow-vault-eso` (lab 03). Sin token
  sólo detienen procesos / listan.
- Los labs 01 y 02 no tocan el cluster ni Docker. El lab 03 crea sus propios
  namespaces con la etiqueta `taskflow.io/lab-owner` y no toca nada más.

## Orden sugerido

1. **01** — qué es la barrier y la master key, Shamir, motores kv-v2.
2. **02** — sellar/desellar en vivo, rotación de llaves y por qué existe el
   auto-unseal (dos Vault: uno custodia, el otro se desella solo).
3. **03** — del Vault al `Secret` de Kubernetes con ESO, rotación automática
   y diagnóstico de fallos (token inválido, Vault sellado).

## Requisitos

- Labs 01 y 02: `curl`, `unzip`, `sha256sum`, `python3`. El binario de Vault
  se descarga de `releases.hashicorp.com` y se verifica contra el SHA256
  publicado; queda cacheado en el directorio temporal del sistema (`$TMPDIR`,
  o `/tmp` si no está definido) bajo `vault-cache`, para no re-descargar.
- Lab 03: `kubectl`, `helm`, `curl`, `python3` y el cluster k3d del
  entorno (`KUBECONFIG` apuntando al cluster). Instala charts pinneados
  (`hashicorp/vault` 0.35.0, `external-secrets/external-secrets` 2.15.0) en
  namespaces propios.

## Documentación por ejercicio

- [`01_lab_vault_configuracion_servidor.md`](01_lab_vault_configuracion_servidor.md)
- [`02_lab_vault_sellado_desellado_rekey.md`](02_lab_vault_sellado_desellado_rekey.md)
- [`03_lab_external_secrets_vault.md`](03_lab_external_secrets_vault.md)

## Limpieza completa del módulo

```bash
VAULT_CLEANUP_CONFIRM=taskflow-vault \
  bash 07/cleanup/01_lab_vault_configuracion_servidor.cleanup.sh

VAULT_CLEANUP_CONFIRM=taskflow-vault-seal \
  bash 07/cleanup/02_lab_vault_sellado_desellado_rekey.cleanup.sh

VAULT_CLEANUP_CONFIRM=taskflow-vault-eso \
  bash 07/cleanup/03_lab_external_secrets_vault.cleanup.sh
```

El cleanup del 03 borra los `ExternalSecret` **antes** de desinstalar ESO:
tienen el finalizer `externalsecret-cleanup`, que sólo remueve el controlador;
si se desinstala ESO primero, el namespace queda colgado en `Terminating`.
