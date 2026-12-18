MÓDULO 07 · HASHICORP VAULT

02_lab_vault_sellado_desellado_rekey
Desafío · 02_lab_vault_sellado_desellado_rekey

Objetivo
Resolver el ejercicio 02_lab_vault_sellado_desellado_rekey del módulo 07. El script generador
deja el escenario armado; la tarea es completar la consigna y verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-infra-vault-seal

Consigna
(sin consigna)
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
La barrier: la única puerta a los datos
Todo lo que Vault guarda —secretos, políticas, configuración de motores— está cifrado en disco
con la master key. Esa master key vive cifrada en el storage y sólo se descifra en memoria
cuando el Vault está desellado.
API / CLI
│ (sellado: 503 a todo, incluso con root token)
▼
┌───────────┐
│ barrier │ ← se abre al reunir el threshold de unseal keys
└───────────┘
│
▼
storage (file)
← en reposo: cifrado con la master key

Del lab 01 ya conocemos el ciclo init → unseal . El lab 02 lo desarma pieza por pieza: demuestra
que un Vault sellado no entrega nada, que el desellado avanza share por share, y que rotar las
llaves invalida las viejas.

❌
✅

✅

❌ Inicializado,

Estado sealed HTTP de /v1/sys/health Se lee un secreto Sin inicializar true 501
sellado true 503
(ni con root token) Desellado, activo false 200
Desellado,
standby false 429
(redirige al activo)
La barrier no es un login. Un token válido no alcanza si la barrier está
cerrada: sin master key en memoria no hay forma de descifrar el storage. El
root token sirve una vez desellado, no antes.

Desellado incremental: el progreso es público
Cada PUT /v1/sys/unseal con una share responde cuánto falta. El contador progress no requiere
token (cualquiera puede ver en qué va el desellado; por eso importa el HTTPS real).
printf '{"key":"%s"}' "$SHARE" > /tmp/k.json
curl -s -X PUT -H 'Content-Type: application/json' \
--data @/tmp/k.json http://127.0.0.1:8200/v1/sys/unseal

sealed=True progress=1/5
sealed=True progress=1/5
sealed=True progress=2/5
sealed=False progress=0/5

← share 1
← la MISMA share otra vez: NO suma
← share 2 (distinta)
← share 3: abrió la barrier

Una share repetida no cuenta dos veces. Shamir identifica cada share por
su contenido: repetirla no acerca al threshold. Es la defensa contra "tengo
la misma llave guardada en dos lugares". El progreso vuelve a 0 al abrir.

Cualquier subconjunto de tamaño threshold sirve: {1,2,3} , {3,4,1} , {5,3,2} ... El lab lo prueba
con un segundo conjunto distinto y con un caso negativo de sólo 2 shares ( sealed=True ,

threshold=3).

REKEY: rotar las llaves sin perder los datos
Un rekey no re-cifra el storage: genera una master key nueva, la cifra con las shares nuevas y deja
la anterior protegida por el threshold viejo. El resultado son shares nuevas; las viejas dejan de
abrir.
# 1) iniciar: el server pide `required` llaves VIEJAS
vault operator rekey -init -key-shares=5 -key-threshold=3 -format=json \
> state/rekey-init.json
# 2) aportar el threshold de llaves VIEJAS (por API: no van en argv)
# 3) la respuesta final trae las 5 shares NUEVAS -> reemplazar en init.json

DetalleComportamiento observado Cancelar a medias DELETE /v1/sys/rekey/init con nonce en el
body Llaves viejas después del rekeySe aceptan al enviarlas, pero al llegar al threshold falla
message authentication failed Efecto secundario del intento viejoResetea el progreso de
desellado a 0 Root tokenSe conserva: no se rota con el rekey Shares/thresholdQuedan en la
nueva config (5/3 si así se pidió)
Un llave vieja no se rechaza al instante. El server la toma como válida
(tiene el formato correcto) y recién al completar el threshold descubre que no
descifra la master key nueva. Por eso hay que gastar el intento completo
antes de probar las llaves nuevas: el intento fallido deja el progreso en 0.

Auto-unseal con `seal "transit"`
El problema real: sin auto-unseal, cada reinicio nace sellado y alguien tiene que reunir el
threshold a mano. La solución es delegar la llave de desellado a otro Vault (el core), usando su
motor transit como KMS.
# edge.hcl
seal "transit" {
address
= "http://127.0.0.1:8200"
token
= "<token de política acotada>"
key_name
= "autounseal"
mount_path
= "transit/"
disable_renewal = "true"
}

# NUNCA el root token

En el core, la política mínima que el edge necesita:
path "transit/encrypt/autounseal" { capabilities = ["update"] }
path "transit/decrypt/autounseal" { capabilities = ["update"] }
path "sys/license/status"
{ capabilities = ["read"] }

### Cuatro consecuencias que el lab verifica
HechoPor qué El edge se inicializa con recovery keys, no unseal keysLa master key la custodia el
proveedor de sellado secret_shares en el init devuelve 400 "not applicable to seal type transit": no
hay shares que partir El edge arranca desellado y sobrevive un reinicioEse es el objetivo: nadie

aporta llaves Si el core está caído, el edge no arrancaEs la dependencia real: sin KMS no hay
llave
El trade-off del auto-unseal: cambia "reunir el threshold" por "depender
del KMS". Si el proveedor no responde, el Vault no sube. Por eso en producción
el proveedor (KMS/transit) va con HA y SLA propio.

### Recovery vs unseal keys
{
"keys": [],
"keys_base64": [],
"recovery_keys": ["...", "...", "..."],
"recovery_keys_base64": ["...", "...", "..."],
"root_token": "..."
}

Las keys vienen listas vacías: no existen unseal keys. Las recovery se usan para operaciones de
emergencia ( generate-root , rekey de recovery), no para desellar.

Endurecer el token del edge
El error típico de laboratorio es pasar el root token del core al seal . Es una escalada: quien lea
edge.hcl obtiene root sobre el core. El lab crea un token hijo con no_parent: true y sólo la política
autounseal , y verifica los dos lados:
# puede cifrar (200)
curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $AUTOTOK" \
-X POST --data '{"plaintext":"dGVzdA=="}' \
http://127.0.0.1:8200/v1/transit/encrypt/autounseal
# 200
# NO puede leer secretos (403)
curl -s -o /dev/null -w '%{http_code}' -H "X-Vault-Token: $AUTOTOK" \
http://127.0.0.1:8200/v1/secret/data/demo
# 403

Flujo del escenario (observado)
Paso 0
Paso 1
Paso 2
Paso 3
Paso 4
Paso 5
Paso 6

escenario + toolchain; restaura el edge a Shamir si quedó en transit
sella el core: health 503, root token no lee, cuerpo sin el secreto
desellado 1/5 → 2/5 → 3/5; share repetida no suma
otro subconjunto (4,3,1) desella; con 2 shares sigue sellado
rekey 5/3 → 5/3: viejas fallan (auth), nuevas desellan
auto-unseal transit en el edge: recovery keys, reinicio, core caído
guardas: root token sólo en core-init.json, init en 0600

Salida real (resumen):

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

Validación con las respuestas
bash 07/scripts/02_lab_vault_sellado_desellado_rekey.sh
bash 07/soluciones/02_lab_vault_sellado_desellado_rekey.answers.sh

PasoVerificación 0Escenario, binario, marca de propiedad, core-init.json en 0600 1Sellado:
sealed=true , 503 , lectura con root token falla, sin fuga del secreto 2Progreso 1→2→3, share
repetida no suma, status 5/3 3Subconjunto alternativo desella; umbral insuficiente no 4Rekey
pide viejas, completa, nuevas sirven, viejas fallan y resetean progreso 5Edge con seal transit :
rechaza secret_shares , 3 recovery keys, arranca solo, sobrevive reinicio, falla sin core 6Root token
sólo en core-init.json ; init 0600 ; .gitignore
RESULTADO: TODAS LAS VERIFICACIONES SOLICITADAS PASARON

Verificado en 8 corridas consecutivas (con rekey previo, sin él y tras regenerar el escenario).
AUTOLAB=0 omite el paso 5 para iterar rápido sin el edge.
Re-ejecutabilidad. El script detecta un rekey pendiente y lo cancela
antes de empezar; restaura el edge a Shamir si la corrida anterior lo dejó con
auto-unseal; y si init.json no abre el storage (llaves rotadas o data/
cambiado) regenera el escenario. El rekey siempre vuelve a 5/3 para que las
corridas sean repetibles.

Errores comunes
SíntomaCausaSolución Vault is already initialized al regenerarUn core viejo sigue ocupando
8200Correr el cleanup; verificar con `ss -ltnp \grep 8200` Health 503 y la lectura falla con todo
"correcto"La barrier está cerrada: es el diseñoDesellar con el threshold message authentication
failed al desellarSe usan llaves viejas tras un rekeyUsar las shares nuevas de init.json El
progreso queda en 0 tras un intentoEl intento fallido resetea el contadorReintentar con llaves
válidas secret_shares devuelve 400 en el edgeCon auto-unseal sólo hay
recovery_shares Inicializar con recovery El edge no arrancaEl core (proveedor transit) está
caídoLevantar el core primero El token del edge puede leer secretosSe usó el root token del
coreToken hijo con política autounseal rekey "en curso" infinitoNonce perdido de una corrida
anterior DELETE /v1/sys/rekey/init con el nonce en el body Los datos no sobreviven al
regenerar data/ del core cambió sin tocar init.json El script detecta la incoherencia y regenera

Para producción (lo que el lab **no** hace)
LabProducción storage "file" storage "raft" con 3–5 nodos (HA) tls_disable = true en
loopbackTLS real; el progress del desellado es público Unseal keys en core-init.json KMS/auto-

unseal o shares repartidas con PGP Bajar el core a manoKMS con HA y SLA; el edge depende de él
Rekey manual 5/3Rekey programado + generate-root ensayado

devops-taskflow · módulo 07 · 02_lab_vault_sellado_desellado_rekey

