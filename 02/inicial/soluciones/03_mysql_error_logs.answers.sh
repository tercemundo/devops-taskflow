#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 03: MySQL error logs
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/03_mysql_error_logs.sh"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mFALLA:\033[0m %s\n' "$*" >&2; exit 1; }

if ! docker images mysql:8.0 -q | grep -q .; then
  step "Escenario no encontrado: ejecutando setup"
  bash "$SETUP" >/dev/null
fi

step "Paso 1 — Correr MySQL SIN parámetros (debe fallar)"
docker run -d --name mysql-mal mysql:8.0 >/dev/null
sleep 3
EXIT_CODE=$(docker inspect mysql-mal --format '{{.State.ExitCode}}')
[[ "$EXIT_CODE" != "0" ]] || die "Debería haber fallado (exit code 0)"
echo "  Exit code: $EXIT_CODE"
ok "Contenedor falló como se esperaba (exit code != 0)"

step "Paso 2 — Ver logs de error"
LOGS=$(docker logs mysql-mal 2>&1)
echo "$LOGS" | grep -qi "password" || die "Logs no muestran error de password"
echo "  Error detectado: $(echo "$LOGS" | grep -i password | head -1)"
ok "docker logs muestra error de MYSQL_ROOT_PASSWORD"

step "Paso 3 — Borrar contenedor fallido"
docker rm -f mysql-mal >/dev/null
ok "Contenedor fallido removido"

step "Paso 4 — Correr MySQL BIEN con variables"
docker run -d \
  --name mysql-bien \
  -e MYSQL_ROOT_PASSWORD=rootpass \
  -e MYSQL_DATABASE=testdb \
  -e MYSQL_USER=devops \
  -e MYSQL_PASSWORD=devpass \
  mysql:8.0 >/dev/null

# Esperar a que el servidor PRINCIPAL esté listo (máx 60s)
# El entrypoint primero levanta un server temporal (socket only, port 0)
# y luego el server principal (port 3306). Esperamos el "port: 3306".
for i in {1..60}; do
  if docker logs mysql-bien 2>&1 | grep -q "port: 3306"; then
    break
  fi
  sleep 1
done

STATUS=$(docker ps --filter name=mysql-bien --format "{{.Status}}")
[[ "$STATUS" == Up* ]] || die "Contenedor no está Up: $STATUS"
echo "  Status: $STATUS"
ok "MySQL corriendo correctamente (puerto 3306 listo)"

step "Paso 5 — Ver logs de éxito (server principal)"
docker logs mysql-bien 2>&1 | grep -q "port: 3306" || die "No dice port: 3306"
ok "Logs muestran server principal en puerto 3306"

step "Paso 6 — Probar conexión cliente (red docker + tcp)"
# Crear red para que el cliente resuelva el nombre
docker network create mysql-test-net 2>/dev/null || true
docker network connect mysql-test-net mysql-bien 2>/dev/null || true

docker run --rm --network mysql-test-net mysql:8.0 \
  mysql --protocol=tcp -hmysql-bien -udevops -pdevpass -e "SELECT 1;" >/dev/null 2>&1
ok "Cliente MySQL conecta y query OK"

docker network disconnect mysql-test-net mysql-bien 2>/dev/null || true
docker network rm mysql-test-net 2>/dev/null || true

step "Paso 7 — Limpieza"
docker rm -f mysql-bien >/dev/null
ok "Contenedor limpio removido"

echo
echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
exit 0
