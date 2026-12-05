# Módulo 09 — HashiCorp Vault

Gestión de secretos real: levantar un Vault, **entender la barrier** (sellado
y desellado) y evitar el desellado manual con **auto-unseal** contra otro Vault.

| # | Lab | Tema | Escenario | Cleanup |
|---|---|---|---|---|
| 01 | `01_lab_vault_configuracion_servidor` | `config.hcl`, `init` (5/3), `unseal`, motores `kv-v2`, versionado y `undelete` | `/tmp/lab-infra-vault` (8200) | `VAULT_CLEANUP_CONFIRM=taskflow-vault` |
| 02 | `02_lab_vault_sellado_desellado_rekey` | barrier, desellado incremental, **rekey** y **auto-unseal `transit`** | `/tmp/lab-infra-vault-seal` (core 8200 / edge 8210) | `VAULT_CLEANUP_CONFIRM=taskflow-vault-seal` |
| 03 | `03_lab_external_secrets_vault` | **Vault en Kubernetes + External Secrets Operator**: `SecretStore`, `ExternalSecret`, rotación y fallas | `/tmp/lab-infra-vault-eso` + `taskflow-vault`/`taskflow-eso`/`taskflow-eso-app` | `VAULT_CLEANUP_CONFIRM=taskflow-vault-eso` |

## Orden sugerido

01 → 02 → 03. El 02 asume los conceptos del 01; el 03 usa Vault como fuente de
secretos para el clúster y cierra el módulo con la integración real.

## Requisitos

- Labs 01–02: `curl`, `python3`, `sha256sum`. **Nada más**: sin cluster, sin
  Docker y sin red (el binario de Vault se descarga una vez y queda cacheado por
  SHA256).
- Lab 03: clúster k3d `tf-lab` operativo + `helm` + `kubectl`.

```bash
export PATH=/home/devops/devops-taskflow-tools/bin:$PATH
export KUBECONFIG=/home/devops/devops-taskflow-tools/kubeconfig

bash scripts/09_hashicorp_vault/01_lab_vault_configuracion_servidor.sh
bash scripts/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.sh
bash scripts/09_hashicorp_vault/03_lab_external_secrets_vault.sh
```

### El binario: una descarga, muchas corridas

El primer uso baja `vault_2.2.2_linux_amd64.zip` (~178 MB) a
`/tmp/opencode/vault-cache` y verifica el SHA256. Las corridas siguientes lo
reutilizan y no vuelven a tocar la red.

## Particularidades

- **Todo es local.** Procesos en `127.0.0.1` sobre `storage "file"` y
  `disable_mlock = true` (sin `IPC_LOCK` el server no arranca en el contenedor).
- **Puertos fijos:** 8200/8201 para el core, 8210/8211 para el edge. Si algo más
  ocupa 8200, los scripts fallan al arrancar: revisar con
  `ss -ltnp | grep -E ':8200|:8210'`.
- **Los `.answers.sh` son re-ejecutables.** El 01 reutiliza `init.json` si el
  Vault ya está inicializado y resetea el secreto; el 02 cancela rekeys
  pendientes, devuelve el edge a Shamir y regenera el escenario si `init.json`
  no abre el `data/` actual.
- **Las escrituras van por API** (`--data @archivo`), no `vault operator unseal`:
  el CLI interactivo falla sin tty y deja las llaves en `argv`.
- **Cleanup con guarda de propiedad:** cada escenario tiene `.taskflow-lab-owner`
  y el cleanup se niega a borrar un directorio ajeno. Sin el token sólo detiene
  los procesos.
- `AUTOLAB=0` (lab 02) omite el bloque de auto-unseal, útil para iterar rápido.
- **El lab 03 es el único que toca el cluster.** Crea `taskflow-vault`,
  `taskflow-eso` y `taskflow-eso-app`, y marca los namespaces con
  `taskflow.io/lab-owner` para que el cleanup no toque nada ajeno.
- **El orden del cleanup del 03 es obligatorio:** primero los `ExternalSecret`
  (tienen finalizers), después desinstalar ESO y borrar los CRDs. Al revés, los
  namespaces quedan en `Terminating`.
- **Trampa del token:** el archivo `state/app-token` no debe tener `\n` final.
  ESO rechaza el token con *"contains non-printable characters"*. El generador lo
  escribe con `sys.stdout.write`. Verificá con `wc -c`.

## Guías

Cada lab tiene su guía en `soluciones/09_hashicorp_vault/<lab>.md`, con la
teoría, la salida real del flujo y una tabla de errores comunes.

## Estado esperado al terminar

```bash
pgrep -af 'vault server' || echo 'sin servidores de lab'
ls -d /tmp/lab-infra-vault /tmp/lab-infra-vault-seal 2>/dev/null || echo 'escenarios borrados'
```

Si corriste los cleanups con token, ningún escenario ni proceso de Vault debe
quedar. Ningún otro servicio del host se ve afectado: los labs no tocan el
cluster, Docker ni otros laboratorios.
