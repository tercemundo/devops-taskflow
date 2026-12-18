# Guion — Lab 02: Vault sellado, desellado y rekey

## 1. La barrier y el proceso de desellado

La barrier es el único punto de entrada a los datos de Vault. Todo lo que
guarda Vault se cifra con la master key antes de cruzar la barrier. Cuando
Vault está sellado, la master key no está en memoria y los datos son
ilegibles. El desellado reconstruye la master key en memoria a partir de
las shares Shamir. Es un proceso incremental: cada share que envías se
suma al progreso, y Vault te dice cuántas faltan. El progreso es público
(lo ves en /v1/sys/unseal), pero sin el threshold completo no hay master
key. Una vez desellado, Vault sirve secretos normalmente.

## 2. Rekey y auto-unseal

Rekey rota la master key sin perder los datos. Generas nuevas shares con
un nuevo threshold, y Vault re-cifra todo el almacenamiento con la nueva
master key. Las llaves viejas quedan invalidadas. Esto es crítico para
rotación de credenciales. El auto-unseal con seal "transit" delega el
desellado a un segundo Vault: el Vault principal pide a un Vault transit
que descifre la master key. Si el Vault transit está disponible, el
principal se desella solo al arrancar. Esto elimina la intervención
manual en producción.

## 3. Endurecimiento y limpieza

El root token del edge (el que usa la app para leer secretos) debe ser de
uso único, corto TTL, y con políticas mínimas. En el lab verificamos que
un token inválido no puede leer secretos (403), que el root token no
aparece en logs ni archivos, y que el almacenamiento persiste en el
filesystem. La limpieza detiene ambos Vaults (principal y transit) y
borra sus directorios de datos.
