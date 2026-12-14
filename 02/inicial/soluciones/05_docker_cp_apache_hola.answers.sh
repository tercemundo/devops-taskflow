#!/usr/bin/env bash
# ============================================================================
# RESPUESTA EJECUTABLE — Lab 05: docker cp Apache hola mundo
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="$HERE/../scripts/05_docker_cp_apache_hola.sh"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK:\033[0m %s\n' "$*"; }
die()  { printf '    \033[31mFALLA:\033[0m %s\n' "$*" >&2; exit 1; }

if ! docker images httpd:2.4 -q | grep -q .; then
  step "Escenario no encontrado: ejecutando setup"
  bash "$SETUP" >/dev/null
fi

step "Paso 1 — Correr Apache"
docker run -d --name mi-apache -p 8080:80 httpd:2.4 >/dev/null
sleep 2
curl -sf http://localhost:8080 | grep -q "It works" || die "Apache no sirve página por defecto"
ok "Apache corriendo en puerto 8080"

step "Paso 2 — Crear index.html local"
echo '<html><body><h1>Hola Mundo desde Docker cp</h1></body></html>' > /tmp/hola.html
[[ -f /tmp/hola.html ]] || die "No se creó /tmp/hola.html"
ok "Archivo local creado"

step "Paso 3 — docker cp host -> contenedor"
docker cp /tmp/hola.html mi-apache:/usr/local/apache2/htdocs/index.html
ok "docker cp copió archivo al contenedor"

step "Paso 4 — Verificar cambio inmediato"
sleep 1
OUT=$(curl -sf http://localhost:8080)
echo "$OUT" | grep -q "Hola Mundo desde Docker cp" || die "Cambio no se ve: $OUT"
echo "  Respuesta: $OUT"
ok "docker cp sobrescribe index.html en caliente"

step "Paso 5 — docker exec alternativa"
docker exec mi-apache sh -c 'echo "<h1>Otra forma</h1>" > /usr/local/apache2/htdocs/index.html'
OUT2=$(curl -sf http://localhost:8080)
echo "$OUT2" | grep -q "Otra forma" || die "exec no funcionó: $OUT2"
ok "docker exec también modifica archivo"

step "Paso 6 — docker cp contenedor -> host"
docker cp mi-apache:/usr/local/apache2/htdocs/index.html /tmp/backup-index.html
[[ -f /tmp/backup-index.html ]] || die "No se copió desde contenedor"
cat /tmp/backup-index.html | grep -q "Otra forma" || die "Contenido incorrecto"
ok "docker cp contenedor->host funciona"

step "Paso 7 — Bonus: commit imagen permanente"
docker run -d --name mi-apache2 -p 8081:80 httpd:2.4 >/dev/null
sleep 1
docker cp /tmp/hola.html mi-apache2:/usr/local/apache2/htdocs/index.html
docker commit mi-apache2 mi-usuario/mi-apache:hola >/dev/null
docker rm -f mi-apache2 >/dev/null

docker run -d --name test-apache -p 8082:80 mi-usuario/mi-apache:hola >/dev/null
sleep 1
OUT3=$(curl -sf http://localhost:8082)
echo "$OUT3" | grep -q "Hola Mundo desde Docker cp" || die "Imagen commit no sirve página: $OUT3"
ok "Imagen commit sirve página personalizada"

step "Paso 8 — Limpieza"
docker rm -f mi-apache test-apache 2>/dev/null || true
docker rmi mi-usuario/mi-apache:hola 2>/dev/null || true
rm -f /tmp/hola.html /tmp/backup-index.html
ok "Limpieza completada"

echo
echo -e "\033[1;32mRESULTADO: TODAS LAS VERIFICACIONES PASARON\033[0m"
exit 0
