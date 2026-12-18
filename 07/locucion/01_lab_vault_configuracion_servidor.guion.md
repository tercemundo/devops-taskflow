# Guion — Lab 01: Vault configuración del servidor

## 1. Qué es Vault y configuración básica

Vault es una herramienta para gestionar secretos de forma segura. No es una
base de datos, no es un gestor de contraseñas para usuarios, no es un
sustituto de HSM. Vault es un servicio que corre con permisos de root, que
tiene una barrera criptográfica que cifra todo lo que guarda, y que
requiere un proceso de inicialización y desellado antes de poder usarse.

La configuración se hace en config.hcl. Definimos el listener en 8200 con
TLS desactivado para el lab, el storage backend en filesystem (archivos
locales en /tmp/lab-infra-vault/data), y telemetría para exponer métricas
en formato Prometheus. El archivo config.hcl se pasa a Vault con el flag
-config al arrancar el proceso.

## 2. Inicialización, desellado y motores kv-v2

Al arrancar por primera vez, Vault está sellado. Ejecutamos vault operator
init con 5 shares y threshold 3. Esto genera una master key dividida en 5
fragmentos Shamir; se necesitan 3 para reconstruirla y desellar. El root
token que devuelve init es la única credencial con acceso total; se guarda
en init.json y NO se debe versionar ni compartir.

Desellamos por API (no con vault operator unseal) enviando las shares al
endpoint /v1/sys/unseal. Una vez desellado, habilitamos dos motores kv-v2:
secret/ y app/. Cada motor tiene su propio accessor y aislamiento total:
lo que escribes en secret/ no se ve en app/ y viceversa.

## 3. Versionado, borrado y limpieza

El motor kv-v2 versiona automáticamente. Cada put crea una nueva versión;
el get sin flag devuelve la última, y con -version=1 se lee la anterior.
El metadata del secreto está en un path distinto al de los datos. Podemos
borrar la última versión (soft delete, marcada como deleted), recuperarla
con undelete, o destruir el contenido de una versión con destroy
(irreversible). La limpieza detiene el proceso Vault, borra el directorio
de datos y el init.json con las llaves. El patrón de resultado confirma
que todo el ciclo funcionó.
