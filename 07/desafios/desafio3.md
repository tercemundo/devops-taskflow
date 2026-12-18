MÓDULO 07 · HASHICORP VAULT

03_lab_external_secrets_vault
Desafío · 03_lab_external_secrets_vault

Objetivo
Resolver el ejercicio 03_lab_external_secrets_vault del módulo 07. El script generador deja el
escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-vault-eso

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
El problema que resuelve ESO
Kubernetes Secret s son base64, no cifrado: cualquiera con get secrets los lee. Vault los guarda
cifrados, con TTL y auditoría. ESO es el puente:
Vault (fuente de verdad)
cluster k8s
┌──────────────────────┐
┌──────────────────────────────┐
│ secret/app/config
│
│ ExternalSecret (en git)
│
│ username: taskflow │◄─────────│
↓ controla
│
│ password: ●●●●●●●●● │
ESO
│ Secret app-secret (runtime) │
└──────────────────────┘
│
↑ monta el Deployment
│
└──────────────────────────────┘

❌ (o con SealedSecrets/SOPS)✅ sólo el

Secret de k8s soloCon ESO Valores en git

ExternalSecret

RotaciónManual (re-apply)Automática ( refreshInterval ) Fuente de verdadEl propio objetoVault (el
Secret es una copia) Si se borra el SecretSe pierdeSe re-sincroniza del proveedor
La regla de oro: en git va el ExternalSecret (la referencia), nunca el Secret (los valores).

Lo que instala el generador (setup, no es el ejercicio)
PiezaChart / versiónNamespace Vault standalone + PVC 64Mi ( local-path ) hashicorp/vault 0.35.0
(app 2.2.2) taskflow-vault External Secrets Operator (3 deployments) external-secrets/externalsecrets 2.15.0 taskflow-eso Motor kv-v2 secret/ + app/config + política app-reader + token—
(en Vault)
Dos trampas de la instalación que el generador resuelve:
1. El readiness probe del chart ejecuta vault status — que sale con error mientras está
sellado. Un Vault recién instalado está sellado, así que esperar Ready es un bloqueo garantizado.
Orden correcto:
helm install (sin --wait) → pod Running → init → unseal → recién ahí Ready

2. El port-forward es al POD, no al Service. Con el Vault sellado no hay endpoints Ready y el
Service no enruta:
kubectl port-forward -n taskflow-vault pod/vault-0 18200:8200
kubectl port-forward -n taskflow-vault svc/vault 18200:8200

#
#

✅
❌ cuelga si está sellado

El token que deja el generador ( state/app-token , 0600) nace con la política de mínimo
privilegio:
path "secret/data/app/*"
{ capabilities = ["read"] }
path "secret/metadata/app/*" { capabilities = ["read"] }

Autoprueba del generador: read=200 · write=403 · sys/mounts=403 . El token anterior se revoca
por accessor en cada corrida: no quedan tokens huérfanos.

El ejercicio: tres objetos y una cadena
### Paso 1 — el token de Vault en un Secret

kubectl create secret generic vault-token \
-n taskflow-eso-app \
--from-file=token=/tmp/lab-infra-vault-eso/state/app-token

El valor sale del archivo (0600): nunca por consola ni dentro de un YAML.
### Paso 2 — SecretStore : dónde y cómo autenticarse
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
name: vault-backend
namespace: taskflow-eso-app
spec:
provider:
vault:
server: http://vault.taskflow-vault.svc.cluster.local:8200
path: secret
# el mount kv
version: v2
# ¡la API de kv-v2!
auth:
tokenSecretRef:
# el token vive en un Secret, no inline
name: vault-token
key: token

kubectl wait --for=condition=Ready secretstore/vault-backend -n taskflow-eso-app --timeout=60s

Ready significa que ESO ya se autenticó contra el Vault y el path es válido. Si el token está
mal: Ready=False y ahí empieza el diagnóstico.

### Paso 3 — ExternalSecret : qué leer y en qué escribir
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
remoteRef:
key: app/config
property: username
- secretKey: APP_PASSWORD
remoteRef:
key: app/config
property: password

# clave en el Secret de k8s
# ruta en el Vault (sin secret/data)
# campo dentro del secreto

En segundos: kubectl get secret app-secret -n taskflow-eso-app existe con APP_USERNAME y
APP_PASSWORD .
Rutas kv-v2: en el remoteRef.key va app/config , no
secret/data/app/config . El path del store ( secret ) más data/ lo

completa ESO. Mezclar las dos notaciones es el error más común (el mismo
del lab 01 con las políticas ACL).

Rotación: la gracia de todo esto
Se cambia el password en Vault (por API; el token app-reader no puede escribir: se usa el root del
escenario):
t=0s
t≤30s
t≤30s

write en Vault (versión nueva)
ESO relee por refreshInterval
el Secret de k8s tiene el valor nuevo — SIN tocar el cluster

El lab compara el Secret contra el Vault tras la rotación: coinciden **sin que nadie re-aplicara
nada**. Esa es la diferencia entre "secrets as code" y "secrets copiados".
Lección operativa: con refreshInterval: 30s , el Secret de k8s queda
desalineado hasta 30s. Para casos críticos se baja el intervalo o se fuerza
un sync (`kubectl annotate externalsecret app-config force-sync="$(date +%s)"
--overwrite` provoca una reconciliación inmediata).

Qué pasa cuando algo falla (probado, no teórico)
### a) Token inválido
status.conditions[Ready]: False, reason=SecretSyncedError
message: could not get secret data from provider

Y lo más importante: el Secret ya sincronizado NO se borra. ESO no destruye lo último que
estuvo bien — las apps siguen funcionando con el valor anterior mientras se arregla el acceso.
### b) Vault sellado
Mismo síntoma ( SecretSyncedError ), porque el proveedor no responde. Tras desellar por API, el
sync se recupera solo (el próximo refresh). El lab verifica el ciclo completo: sellar → error →
desellar → Ready=True .
ESO no desella (no debe poder): el desellado sigue siendo un evento
operativo manual — o de auto-unseal, como en el lab 02.

ClusterSecretStore: un store para todo el cluster
SecretStore es namespaced. Para consumir desde cualquier namespace:

apiVersion: external-secrets.io/v1
kind: ClusterSecretStore
metadata:
name: vault-cluster-backend
spec:
provider:
vault:
server: http://vault.taskflow-vault.svc.cluster.local:8200
path: secret
version: v2
auth:
tokenSecretRef:
name: vault-token
key: token
namespace: taskflow-eso-cross
# ¡dónde buscar el Secret del token!

El lab crea un ExternalSecret en taskflow-eso-cross (namespace aparte) que sincroniza vía ese
store. Detalle fino: el tokenSecretRef necesita namespace porque el Secret del token no está en el
namespace del store cluster-scoped.
En producción, un ClusterSecretStore es más cómodo y más peligroso: who
puede crear ExternalSecret s que lo usen lo decide un RBAC sobre el CRD,
no el store.

`creationPolicy`: Owner vs Orphan
creationPolicy Al borrar el ExternalSecret Uso Owner (default)Borra el Secret targetCiclo de vida

atado a ESO Orphan El Secret sobreviveMigraciones, adopción gradual
Verificado en el lab: borrar app-config (Owner) elimina app-secret ; borrar orphan-config (Orphan)
deja orphan-secret vivo.

Validación con las respuestas
bash 07/scripts/03_lab_external_secrets_vault.sh
bash 07/soluciones/03_lab_external_secrets_vault.answers.sh

RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

PasoVerificación 0Releases y deployments de ESO, CRDs, Vault desellado (auto-unseal si arrancó
sellado) 1Secret vault-token desde archivo; el token no está en ningún manifiesto 2 SecretStore
Ready con token auth + kv v2 3 ExternalSecret Ready/SecretSynced; valores idénticos al Vault (sin
imprimirlos) 4Rotación en Vault → Secret actualizado dentro del refreshInterval 5Token inválido →
SecretSyncedError , el Secret sobrevive, restaurar → Ready 6Sellado → error; desellado por API →
recuperación automática 7 ClusterSecretStore + sync cross-namespace 8 creationPolicy Owner
borra / Orphan conserva 9Sin tokens en manifiestos, token en 0600, política read-only intacta
Corridas verificadas: 3 consecutivas + ciclo frío (tras cleanup total) + cleanup sin token / con
token.

Errores comunes
SíntomaCausaSolución helm install cuelga en --wait readiness probe = vault status
(sellado)Instalar sin --wait , unseal, y esperar Ready después El port-forward al svc/vault no
conectaSin endpoints Ready (sellado)PF al pod: pod/vault-0 SecretStore nunca Ready Token

inválido / server inalcanzableRevisar el Secret vault-token ; probar el token contra
/v1/secret/data/... ExternalSecret en SecretSyncedError Vault sellado o token sin
permisosDesellar; verificar token capabilities secret/data/app/config 403 en el Vault con
ESORuta mal formada (kv-v2) o política sin data/ path "secret/data/app/*" ; version: v2 en el
store El Secret no se actualiza tras rotar refreshInterval largoEsperar el intervalo o forzar
reconciliación con un annotation Namespace clavado en Terminating ESO desinstalado antes de
borrar ExternalSecretsPatch de finalizers (o mejor: borrarlos antes, como hace el cleanup)
Unauthorized al crear SecretStore con ClusterStoreFalta namespace en el tokenSecretRef Agregarlo
apuntando al ns donde vive el Secret del token El Secret target desaparece creationPolicy:
Owner Usar Orphan si el ciclo de vida es externo

devops-taskflow · módulo 07 · 03_lab_external_secrets_vault

