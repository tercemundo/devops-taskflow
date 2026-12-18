# Locución — Módulo 07 (Vault + External Secrets)

Video con voz narrada del laboratorio del módulo, generado con el pipeline
del framework (guion → voz IA → demo → ascii-cinema → MP4).

- **Voz:** `es-AR-TomasNeural` (edge-tts). *Divulgación: voz generada por IA.*
- **Guiones:** en esta misma carpeta (`<lab>.guion.md`, prosa sin comandos).
- **Sincronización:** la narración de cada paso se ajusta a la duración real
  del paso grabado; video y audio terminan juntos.

| # | Video | Tema | Duración |
|---|---|---|---|
| 01 | `01_lab_vault_configuracion_servidor.mp4` | Configuración del servidor Vault: `config.hcl` línea por línea, `operator init` (5 shares / threshold 3), desellado por API, motores `kv-v2`, métricas | ~2:09 |
| 02 | `02_lab_vault_sellado_desellado_rekey.mp4` | La barrier, desellado incremental, **rekey** que invalida llaves viejas, **auto-unseal** con `seal "transit"` contra un segundo Vault, endurecimiento del token edge | ~1:39 |
| 03 | `03_lab_external_secrets_vault.mp4` | External Secrets Operator: `SecretStore` + `ExternalSecret`, rotación automática por `refreshInterval`, fallas por token inválido o Vault sellado, `ClusterSecretStore` y `creationPolicy: Orphan` | ~3:29 |

**Total: 3 videos, ~7:17, ~19 MB.**

---

## Generación (sólo referencia)

```bash
bash scripts/gen-clase.sh 01_lab_vault_configuracion_servidor        # lab 01
bash scripts/gen-clase.sh 02_lab_vault_sellado_desellado_rekey       # lab 02
bash scripts/gen-clase.sh 03_lab_external_secrets_vault              # lab 03
```