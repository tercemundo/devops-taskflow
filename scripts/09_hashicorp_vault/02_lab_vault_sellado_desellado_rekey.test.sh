#!/usr/bin/env bash
# Prueba integral del lab 02 de 09_hashicorp_vault.
# Uso: bash scripts/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.test.sh
#
# Bugs corregidos respecto de la versión anterior:
#   . El paso 1 probaba el cleanup "sin token" sobre un escenario INEXISTENTE
#     (nadie lo había generado), así que siempre reportaba "workdir borrado
#     (MAL)". Ahora el escenario se genera antes de probar.
#   . El paso 7 hacía `rm -rf` del workdir con el core TODAVÍA VIVO, dejando un
#     `vault server` huérfano con cwd/exe borrados ocupando el puerto 8200.
#     Ahora se detienen los servers (cleanup con validación por cmdline) antes
#     de borrar nada.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$HERE"
A=soluciones/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.answers.sh
G=scripts/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.sh
C=cleanup/09_hashicorp_vault/02_lab_vault_sellado_desellado_rekey.cleanup.sh
WORK=/tmp/lab-infra-vault-seal
TOKEN=taskflow-vault-seal

fails=0
bad() { echo "MAL: $*"; fails=$((fails+1)); }

# Detiene servers de ESTE lab (valida cmdline) y borra el escenario.
teardown() {
  bash "$C" >/dev/null 2>&1 || true           # sin token: sólo detiene
  sleep 1
  if pgrep -f "vault server -config=$WORK" >/dev/null; then
    bad "quedó un vault server vivo tras el cleanup sin token"
    pkill -f "vault server -config=$WORK" || true
    sleep 1
  fi
  VAULT_CLEANUP_CONFIRM=$TOKEN bash "$C" >/dev/null 2>&1 || true
  [[ -e "$WORK" ]] && { bad "el workdir sigue existiendo"; rm -rf -- "$WORK"; }
  return 0
}

echo '##### 0. Punto de partida limpio #####'
if [[ -e "$WORK" ]]; then
  echo "aviso: quedó un escenario de una corrida anterior (se limpia)"
fi
teardown
[[ -e "$WORK" ]] && bad 'el teardown no pudo borrar el workdir'
pgrep -f "vault server -config=$WORK" >/dev/null && bad 'server previo vivo' || echo 'OK: sin servers previos'

echo '##### 1. Generar escenario, luego cleanup SIN token: detiene pero NO borra #####'
bash "$G" > /tmp/opencode/lab09-02-gen.log 2>&1
[[ -d "$WORK" ]] && echo 'OK: escenario generado' || bad 'el generador no creó el escenario'
pgrep -f "vault server -config=$WORK" >/dev/null && echo 'OK: core arriba' || bad 'el core no quedó vivo'

bash "$C"
[[ -d "$WORK" ]] && echo 'OK: workdir presente (correcto)' || bad 'workdir borrado sin token'
pgrep -f "vault server -config=$WORK" >/dev/null && bad 'server vivo tras cleanup' || echo 'OK: servers detenidos'

echo '##### 2. CLEANUP con token #####'
VAULT_CLEANUP_CONFIRM=$TOKEN bash "$C"
[[ -e "$WORK" ]] && bad 'WORKDIR SIGUE' || echo 'OK: workdir eliminado'

echo '##### 3. CLEANUP idempotente #####'
VAULT_CLEANUP_CONFIRM=$TOKEN bash "$C" | tail -3

echo '##### 4. RESPUESTAS desde cero (ciclo frío) #####'
bash "$A" > /tmp/opencode/lab09-02-cold.log 2>&1
rc=$?
nf=$(grep -c 'FALLA:' /tmp/opencode/lab09-02-cold.log || true)
grep -q 'TODAS LAS VERIFICACIONES' /tmp/opencode/lab09-02-cold.log && echo 'OK: cold pasó' || bad "cold no terminó bien (exit=$rc)"
[[ "$nf" == 0 ]] && echo "OK: 0 FALLA real (exit=$rc)" || bad "$nf FALLA en cold"

echo '##### 5. GUARDA marca ajena #####'
teardown
mkdir -p "$WORK"
printf 'otro\n' > "$WORK/.taskflow-lab-owner"
printf 'x\n' > "$WORK/ajeno.txt"
if VAULT_CLEANUP_CONFIRM=$TOKEN bash "$C" >/dev/null 2>&1; then
  bad 'borró un workdir ajeno'
else
  echo 'OK: se negó'
fi
[[ "$(cat "$WORK/ajeno.txt" 2>/dev/null)" == 'x' ]] && echo 'OK: archivo ajeno intacto' || bad 'archivo ajeno modificado'
rm -rf -- "$WORK"

echo '##### 6. RESPUESTAS recrean tras la guarda #####'
bash "$A" > /tmp/opencode/lab09-02-final.log 2>&1
rc=$?
nf=$(grep -c 'FALLA:' /tmp/opencode/lab09-02-final.log || true)
grep -q 'TODAS LAS VERIFICACIONES' /tmp/opencode/lab09-02-final.log && echo 'OK: rerun pasó' || bad "rerun no terminó bien (exit=$rc)"
[[ "$nf" == 0 ]] && echo "OK: 0 FALLA real (exit=$rc)" || bad "$nf FALLA en rerun"

echo '##### 7. Pid de otro lab no se mata #####'
# Se respalda el core.pid REAL: el paso 8 tiene que poder detener el core de
# verdad, y acá se pisa el pidfile con el de un proceso ajeno para la prueba.
REAL_PID_FILE="$(mktemp /tmp/opencode/corepid-XXXXXX)"
cp -f -- "$WORK/core.pid" "$REAL_PID_FILE" 2>/dev/null || : 
sleep 600 > /dev/null 2>&1 &
SPY=$!
printf '02_lab_vault_sellado_desellado_rekey\n' > "$WORK/.taskflow-lab-owner"
echo "$SPY" > "$WORK/core.pid"
bash "$C" 2>&1 | grep -E 'AVISO|no parece' >/dev/null \
  && echo 'OK: avisó que el pid no es de este lab' || bad 'no avisó sobre el pid ajeno'
kill -0 "$SPY" 2>/dev/null && echo 'OK: proceso ajeno vivo' || bad 'mató el proceso ajeno'
kill "$SPY" 2>/dev/null || true
# Restaurar el pidfile real para que el teardown detenga el core de este lab.
cp -f -- "$REAL_PID_FILE" "$WORK/core.pid" 2>/dev/null || :
rm -f -- "$REAL_PID_FILE"

echo '##### 8. Teardown final: sin servers, sin workdir #####'
teardown
pgrep -f "vault server -config=$WORK" >/dev/null && bad 'quedó un server vivo' || echo 'OK: sin servers'
[[ -d "$WORK" ]] && bad 'quedó el workdir' || echo 'OK: sin workdir'
ss -ltn 2>/dev/null | grep -qE ':8200|:8210' && bad 'puerto 8200/8210 ocupado' || echo 'OK: puertos libres'

echo '##### FIN #####'
if [[ "$fails" -ne 0 ]]; then echo "RESULTADO: $fails comprobaciones MAL"; exit 1; fi
echo 'RESULTADO: todas las comprobaciones del arnés pasaron'
