# Guion — `08_lab_nodejs_express_npm` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio ocho: Node.js con Express, gestor de paquetes npm, package.json
y package-lock.json, testing con Jest. El objetivo es ver el mismo patrón
de integración continua pero en el ecosistema JavaScript: dependencias
declaradas en package.json, lockfile generado por npm ci, tests con
supertest, build multi-stage y publicación en registry local. La API es
la misma calculadora de sumas y restas, ahora en Express.

## 2. La solución paso a paso

La solución ejecuta npm ci, que instala exactamente lo que dice el
package-lock.json garantizando builds reproducibles, y después npm test
con Jest y supertest, validando healthcheck, suma, resta y validación de
tipos. El workflow de Gitea Actions usa builtin:checkout, actions/setup-node
con cache de npm, npm ci y npm test. La imagen Docker es multi-stage:
builder que hace npm ci --omit=dev y runtime que copia solo node_modules
de producción. El smoke test levanta el contenedor en puerto 3000 y verifica
/healthz, POST /suma y POST /resta. En modo opt-in publica en el registry
local y descarga el tag único para probar la imagen remota.

## 3. Verificación y cierre

Las verificaciones confirman que npm ci y npm test pasan, el workflow usa
builtin:checkout y setup-node con cache, la imagen multi-stage corre como
usuario no root, y el smoke test valida los endpoints. La limpieza elimina
contenedor, imágenes y directorio; en modo live borra solo el tag exacto
en el registry. En el próximo laboratorio vemos Java con Maven y pom.xml.
