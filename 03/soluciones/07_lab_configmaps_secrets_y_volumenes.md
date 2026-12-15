# Solución — `03_lab_configmaps_secrets_y_volumenes.sh`

**Script generador:** `03/scripts/03_lab_configmaps_secrets_y_volumenes.sh`
**Escenario creado en:** `/tmp/lab-k8s-config-secrets`
**Tema:** ConfigMaps y Secrets — inyección como variables de entorno y como archivos montados, con recarga en caliente.

**Requisitos:** cluster + `kubectl` conectado.

---

## 1. Generar el escenario

```bash
bash 03/scripts/03_lab_configmaps_secrets_y_volumenes.sh
cd /tmp/lab-k8s-config-secrets
ls     # configmap-app.yaml  pod-consumer.yaml
```

---

## 2. Paso 1 — namespace

```bash
kubectl create ns taskflow-cfg
kubectl get ns taskflow-cfg
```

---

## 3. Paso 2 — Secret de forma **imperativa** (sin YAML en claro)

```bash
kubectl -n taskflow-cfg create secret generic mariadb-secret \
  --from-literal=password='S3cr3tP@ss2026'
```

> El objetivo de la consigna es que **no** quede la contraseña en un archivo trackeado
> en el repo.

Verificación:

```bash
kubectl -n taskflow-cfg get secret mariadb-secret
kubectl -n taskflow-cfg describe secret mariadb-secret
# Data → password: 14 bytes (muestra la clave y el tamaño, no el valor)
```

No hace falta decodificar ni imprimir el valor. El `.answers.sh` comprueba la inyección
correcta sin exponer la contraseña en su salida.

Errores típicos acá:

```bash
# Si el namespace no existe:  Error from server (NotFound): namespaces "taskflow-cfg" not found
# Si ya existe:               Error from server (AlreadyExists): secrets "mariadb-secret" exists
#   → kubectl -n taskflow-cfg delete secret mariadb-secret
```

---

## 4. Paso 3 — aplicar ConfigMap y Pod

```bash
kubectl apply -f configmap-app.yaml
kubectl apply -f pod-consumer.yaml

kubectl -n taskflow-cfg get cm,pod
kubectl -n taskflow-cfg describe cm taskflow-config
```

Esperar a `1/1`:

```bash
kubectl -n taskflow-cfg wait --for=condition=Ready pod/taskflow-env-demo --timeout=120s
kubectl -n taskflow-cfg get pod taskflow-env-demo
```

---

## 5. Paso 4 — verificar las 3 formas de consumo

### 5.1 — Variables de entorno (`envFrom` + `env`)

```bash
kubectl -n taskflow-cfg logs taskflow-env-demo | head -40
```

Buscá en la salida:

```
APP_ENV=production                 ← desde configMapRef (envFrom, inyecta TODAS las keys)
AUDIT_URL=http://audit-worker:8001
DB_PASSWORD=S3cr3tP@ss2026        ← desde secretKeyRef (sólo la key 'password')
...
```

Comprobación punto por punto:

```bash
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv APP_ENV        # production
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv AUDIT_URL      # http://audit-worker:8001
kubectl -n taskflow-cfg exec taskflow-env-demo -- \
  sh -c 'test "$DB_PASSWORD" = "S3cr3tP@ss2026"' \
  && echo 'DB_PASSWORD correcta (sin mostrar el valor)'
```

### 5.2 — Archivo montado (`volumeMounts`)

```bash
kubectl -n taskflow-cfg exec taskflow-env-demo -- cat /etc/taskflow/app.ini
```

```
[database]
pool_size = 15
timeout = 30
```

```bash
kubectl -n taskflow-cfg exec taskflow-env-demo -- ls -l /etc/taskflow/
# → lrwxrwxrwx ... app.ini -> ..data/app.ini
# Es el mecanismo de escritura atómica del volumen ConfigMap, NO subPath.
```

El `items:` del YAML sólo monta **la key `app.ini`**, por eso en el directorio
montado no aparecen `APP_ENV` ni `AUDIT_URL`.

Con la validación clásica, `envFrom` inyecta keys como `APP_ENV` y `AUDIT_URL`, pero
omite nombres como `app.ini` y registra un evento. Versiones con validación relajada de
variables pueden aceptar también `app.ini`; no conviene depender de esa key como variable.
El montaje selectivo mediante `items` funciona igual en ambos casos.

---

## 6. Paso 5 — recarga en caliente del ConfigMap

```bash
# Editá pool_size de 15 a 50
kubectl -n taskflow-cfg patch configmap taskflow-config --type merge \
  -p '{"data":{"app.ini":"[database]\npool_size = 50\ntimeout = 30\n"}}'
```

(Alternativa interactiva: `kubectl -n taskflow-cfg edit cm taskflow-config`)

Esperar la sincronización del kubelet y de la caché con polling (puede superar 60 s;
acá le damos hasta 180 s):

```bash
for i in $(seq 1 36); do
  if kubectl -n taskflow-cfg exec taskflow-env-demo -- \
    cat /etc/taskflow/app.ini | grep -q '^pool_size = 50$'; then
    break
  fi
  sleep 5
done
kubectl -n taskflow-cfg exec taskflow-env-demo -- cat /etc/taskflow/app.ini
```

```
[database]
pool_size = 50      ← ✅ cambió sin reiniciar el Pod
timeout = 30
```

Confirmá que **no** se reinició nada:

```bash
kubectl -n taskflow-cfg get pod taskflow-env-demo \
  -o jsonpath='{range .status.containerStatuses[*]}restarts={{.restartCount}} started={{.state.running.startedAt}}{"\n"}{end}'
```

### ⚠️ El concepto clave del lab

| Forma de consumo | ¿Se actualiza en caliente? |
|---|---|
| **Archivo montado** (`volumes` + `volumeMounts`) | **Sí**, tras la sincronización del volumen |
| **Variable de entorno** (`env` / `envFrom`) | **No**. El contenedor se creó con ese valor; cambia sólo al recrear el Pod |

Demostración de la fila 2:

```bash
kubectl -n taskflow-cfg patch configmap taskflow-config --type merge -p '{"data":{"APP_ENV":"staging"}}'
kubectl -n taskflow-cfg get cm taskflow-config -o jsonpath='{.data.APP_ENV}'; echo
# → staging (la API ya tiene el valor nuevo)
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv APP_ENV
# → sigue "production"     ← env NO se refresca

# Es un Pod bare: no hay controlador que lo recree. Hay que borrarlo Y reaplicarlo.
kubectl -n taskflow-cfg delete pod taskflow-env-demo
kubectl apply -f pod-consumer.yaml
kubectl -n taskflow-cfg wait --for=condition=Ready pod/taskflow-env-demo --timeout=120s
kubectl -n taskflow-cfg exec taskflow-env-demo -- printenv APP_ENV
# → staging   ← ahora sí, con Pod nuevo
```

> **Conclusión:** configuración que cambia en caliente → montala como archivo.
> Secretos y datos de arranque → env está bien (o mejor: `secretKeyRef` + rotación).

---

## 7. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `env` muestra el valor viejo | Comportamiento esperado de env | Recrear el Pod o usar archivo montado |
| El archivo no aparece en `/etc/taskflow` | Falta `volumes` en el Pod o `items` apunta a otra key | Revisá `volumes[].configMap.name` y `items.path` |
| `envFrom` inyecta de más | `envFrom` trae **todas** las keys del CM | Usá `env.valueFrom.configMapKeyRef` para filtrar |
| El archivo tarda en actualizarse | Sincronización del kubelet y caché | Hacé polling con timeout; para forzarlo: borrá el Pod y reaplicá el manifiesto |
| Secret en el YAML del repo | Mala práctica | `kubectl create secret ... --from-literal` / External Secrets / Sealed Secrets |
| `Conflict` al recrear el pod | El Pod es de tipo bare Pod (sin controller) | `kubectl delete pod` y `apply` de nuevo |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/03_lab_configmaps_secrets_y_volumenes.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 03_lab_configmaps_secrets_y_volumenes
```

## 8. Limpieza

Desde la raíz del repositorio:

```bash
bash 03/cleanup/03_lab_configmaps_secrets_y_volumenes.cleanup.sh
```

El cleanup es idempotente y borra únicamente `taskflow-cfg` y
`/tmp/lab-k8s-config-secrets`.

**Extra de seguridad:** si el secreto estaba versionado en Git, hay que sacarlo del
histórico (`git filter-repo`) **y** rotar la contraseña: `base64 -d` es reversible por
cualquiera con acceso al clúster.
