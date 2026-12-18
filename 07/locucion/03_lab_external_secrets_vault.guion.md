# Guion — Lab 03: External Secrets Operator con Vault

## 1. El problema y la solución ESO

Las aplicaciones en Kubernetes necesitan secretos: contraseñas de BD, API
keys, certificados. Hardcodearlos en Git es inseguro; ponerlos en Secret
de Kubernetes manualmente no escala. External Secrets Operator (ESO) resuelve
esto: sincroniza secretos de un proveedor externo (Vault, AWS Secrets
Manager, Azure Key Vault) a Secrets nativos de Kubernetes. ESO corre como
controlador en el cluster, y tú declaras qué secretos quieres sincronizar.

## 2. Tres objetos y la cadena de sincronización

El ejercicio crea tres objetos: SecretStore (conexión a Vault en el
namespace), ExternalSecret (qué secreto de Vault traer y a qué Secret de
Kubernetes escribir), y el Secret resultante que la app consume. El
SecretStore referencia un Secret de Kubernetes con el token de Vault.
El ExternalSecret usa una clave del motor kv-v2 de Vault y mapea sus
campos al Secret de Kubernetes. La sincronización es periódica (refreshInterval).

## 3. Rotación, fallos y limpieza

La rotación es automática: cambias el valor en Vault, ESO lo detecta en el
siguiente intervalo y actualiza el Secret de Kubernetes. Si Vault está
sellado o el token expira, ESO reporta error en el status del
ExternalSecret pero el Secret viejo sigue disponible (creationPolicy:
Orphan evita borrarlo al borrar el ExternalSecret). ClusterSecretStore
extiende esto a todo el cluster. La limpieza borra los objetos ESO y el
namespace, pero deja el Secret huérfano si usaste Orphan.
