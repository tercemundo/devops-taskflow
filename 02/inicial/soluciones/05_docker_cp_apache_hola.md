# Solución — `05_docker_cp_apache_hola.sh`

**Script generador:** `02/inicial/scripts/05_docker_cp_apache_hola.sh`
**Tema:** `docker cp` — copiar archivos entre host y contenedor (y viceversa). Ejemplo: sobrescribir `index.html` de Apache.

---

## 0. Generar el escenario

```bash
bash 02/inicial/scripts/05_docker_cp_apache_hola.sh
```

El script ya deja `httpd:2.4` (Apache) descargada.

---

## 1. Correr Apache en segundo plano

```bash
docker run -d --name mi-apache -p 8080:80 httpd:2.4
```

- `-d` = detached.
- `-p 8080:80` = publica el puerto 80 del contenedor en el 8080 del host.
- `httpd:2.4` = imagen oficial de Apache HTTP Server.

---

## 2. Ver la página por defecto

```bash
curl -s http://localhost:8080 | head -5
```

Salida:
```html
<html><body><h1>It works!</h1></body></html>
```

---

## 3. Crear tu `index.html` local

```bash
echo '<html><body><h1>Hola Mundo desde Docker cp</h1></body></html>' > /tmp/hola.html
```

---

## 4. **Copiar al contenedor** con `docker cp` (host → contenedor)

```bash
docker cp /tmp/hola.html mi-apache:/usr/local/apache2/htdocs/index.html
```

- `docker cp <origen> <contenedor>:<destino>` = host → contenedor.
- `/usr/local/apache2/htdocs/` = DocumentRoot por defecto de la imagen `httpd`.
- **Sobrescribe** el `index.html` original **en caliente** (sin reiniciar Apache).

---

## 5. Verificar el cambio inmediato

```bash
curl -s http://localhost:8080
```

Salida:
```html
<html><body><h1>Hola Mundo desde Docker cp</h1></body></html>
```

> **Clave:** `docker cp` copia directo al filesystem del contenedor corriendo. No hay que rebuildar ni reiniciar.

---

## 6. Alternativa: crear archivo DENTRO del contenedor (`docker exec`)

```bash
docker exec mi-apache sh -c 'echo "<h1>Otra forma</h1>" > /usr/local/apache2/htdocs/index.html'
curl -s http://localhost:8080
```

- `docker exec` ejecuta un comando **dentro** del contenedor ya corriendo.
- Útil para comandos rápidos, pero `cp` es mejor para archivos binarios o grandes.

---

## 7. Copiar **desde** el contenedor al host (contenedor → host)

```bash
docker cp mi-apache:/usr/local/apache2/htdocs/index.html /tmp/backup-index.html
cat /tmp/backup-index.html
```

Útil para: extraer logs, configs generadas, dumps de BD, etc.

---

## 8. Detener y borrar el contenedor

```bash
docker rm -f mi-apache
```

---

## 9. **Bonus: Imagen permanente** con tu página (commit)

Si querés que la imagen **ya traiga** tu `index.html` sin tener que hacer `cp` cada vez:

```bash
# 1. Corré contenedor base
docker run -d --name mi-apache2 -p 8081:80 httpd:2.4

# 2. Copiá tu archivo
docker cp /tmp/hola.html mi-apache2:/usr/local/apache2/htdocs/index.html

# 3. Hacé commit a imagen nueva
docker commit mi-apache2 mi-usuario/mi-apache:hola

# 4. Limpiá contenedor
docker rm -f mi-apache2

# 5. Probá la imagen nueva
docker run -d --name test-apache -p 8082:80 mi-usuario/mi-apache:hola
curl -s http://localhost:8082
# <html><body><h1>Hola Mundo desde Docker cp</h1></body></html>

# 6. Limpieza
docker rm -f test-apache
docker rmi mi-usuario/mi-apache:hola
```

> **Nota:** Para producción, lo correcto es un `Dockerfile` con `COPY index.html /usr/local/apache2/htdocs/`. El `commit` es para pruebas rápidas.

---

## Verificaciones

| # | Qué comprueba | Cómo |
|---|---|---|
| 1 | Apache sirve página por defecto | `curl -s http://localhost:8080 | grep -q "It works"` |
| 2 | `docker cp` sobrescribe index.html | `curl -s http://localhost:8080 | grep -q "Hola Mundo"` |
| 3 | `docker exec` también modifica | `docker exec ... echo ...` + `curl` verifica |
| 4 | `docker cp` contenedor → host funciona | `docker cp ... /tmp/backup.html` + `cat` verifica |
| 5 | Imagen commit sirve la página | `docker run ... mi-usuario/mi-apache:hola` + `curl` verifica |

---

## Errores frecuentes

1. **`docker cp: no such file or directory`** → La ruta destino no existe. En `httpd`, el DocumentRoot es `/usr/local/apache2/htdocs/`. En `nginx` es `/usr/share/nginx/html/`. Verificá con `docker exec mi-apache ls /usr/local/apache2/htdocs/`.
2. **Permisos denegados** → Si el archivo en el host es de root y el contenedor corre como usuario no-root, puede fallar. Usá `docker cp` como root (sudo) o ajustá permisos.
3. **Cambio no se ve en el navegador** → Cache del navegador. Usá `curl` o `Ctrl+Shift+R` (hard refresh).
4. **Puerto 8080 ocupado** → Cambiá el puerto host: `-p 8081:80`, `-p 8082:80`, etc.

---

## `docker cp` — Resumen de sintaxis

| Dirección | Comando |
|---|---|
| Host → Contenedor | `docker cp /ruta/local contenedor:/ruta/contenedor` |
| Contenedor → Host | `docker cp contenedor:/ruta/contenedor /ruta/local` |
| Contenedor → Contenedor | `docker cp cont1:/archivo cont2:/archivo` (vía host intermedio) |

---

## Limpieza

```bash
bash 02/inicial/cleanup/05_docker_cp_apache_hola.cleanup.sh
```
