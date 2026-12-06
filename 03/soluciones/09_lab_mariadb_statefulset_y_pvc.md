# Solución — `09_lab_mariadb_statefulset_y_pvc.sh`

**Script generador:** `03/scripts/09_lab_mariadb_statefulset_y_pvc.sh`  
**Escenario creado en:** `/tmp/lab-k8s-storage`  
**Tema:** Service headless, StatefulSet, identidad estable y persistencia con PVC/PV.

**Requisitos:** `kubectl`, un clúster accesible, una StorageClass marcada como
`default` y un aprovisionador dinámico compatible con `ReadWriteOnce`.

```bash
kubectl version --client
kubectl cluster-info
kubectl get storageclass
```

El manifiesto **no fija `storageClassName`** ni presupone `local-path`: omite ese campo
para que el clúster use su StorageClass por defecto.

---

## 1. Generar el escenario

```bash
bash 03/scripts/09_lab_mariadb_statefulset_y_pvc.sh
cd /tmp/lab-k8s-storage
ls
# mariadb-service.yaml  mariadb-statefulset.yaml
```

El generador sólo escribe esos manifiestos en `/tmp`. No contiene ni crea el Secret.

- Service `mariadb`: `clusterIP: None` (headless), puerto TCP 3306.
- StatefulSet `mariadb`: una réplica de `mariadb:11.4`, `serviceName: mariadb`.
- Volumen `data`: montado en `/var/lib/mysql`.
- `volumeClaimTemplates`: solicita un PVC de **1 Gi** y `ReadWriteOnce` usando la clase
  por defecto.
- `startupProbe` y `readinessProbe`: ejecutan un `SELECT 1` autenticado por TCP en
  `127.0.0.1`, sin publicar la contraseña en la sonda.

---

## 2. Namespace y Secret imperativo

Usá valores ficticios exclusivamente para este laboratorio. Se pasan mediante variables
y el objeto generado por `dry-run=client` viaja directamente a `kubectl apply`: no se
crea un YAML con credenciales en el repositorio ni en `/tmp`.

```bash
DB_ROOT_PASSWORD="${LAB_DB_ROOT_PASSWORD:-Lab09-Root-Ficticia-NoUsar}"
DB_PASSWORD="${LAB_DB_PASSWORD:-Lab09-User-Ficticia-NoUsar}"

kubectl create namespace taskflow-storage --dry-run=client -o yaml | kubectl apply -f -
kubectl -n taskflow-storage create secret generic mariadb-secret \
  --from-literal=root-password="$DB_ROOT_PASSWORD" \
  --from-literal=password="$DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
unset DB_ROOT_PASSWORD DB_PASSWORD
```

Verificación segura (muestra nombre, tipo y cantidad de claves, no sus valores):

```bash
kubectl -n taskflow-storage get secret mariadb-secret
```

No ejecutes `get secret -o yaml`, no decodifiques `.data`, no uses `printenv` sobre las
variables de MariaDB ni habilites `set -x`: todo eso podría exponer credenciales.

El StatefulSet consume las claves así:

| Variable en el contenedor | Origen |
|---|---|
| `MARIADB_ROOT_PASSWORD` | `mariadb-secret`, clave `root-password` |
| `MARIADB_PASSWORD` | `mariadb-secret`, clave `password` |
| `MARIADB_DATABASE` | valor `taskflow` |
| `MARIADB_USER` | valor `taskflow` |

---

## 3. Aplicar y esperar el StatefulSet Ready

```bash
kubectl apply -f mariadb-service.yaml -f mariadb-statefulset.yaml
kubectl -n taskflow-storage rollout status statefulset/mariadb --timeout=420s
kubectl -n taskflow-storage wait --for=condition=Ready pod/mariadb-0 --timeout=300s
kubectl -n taskflow-storage get statefulset,pod,svc,pvc -o wide
```

El PVC creado por la plantilla se llama **`data-mariadb-0`**: nombre del volumen
(`data`) + nombre del StatefulSet (`mariadb`) + ordinal (`0`). Esperá que esté `Bound`.

La sonda de startup tolera la inicialización de MariaDB y evita que readiness se evalúe
antes de tiempo. Ambas sondas ejecutan este query autenticado por TCP, no sólo un ping:

```bash
MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb \
  --host=127.0.0.1 --protocol=TCP --user=root \
  --batch --skip-column-names --execute="SELECT 1"
```

`mariadb-admin ping --silent` por sí solo **no garantiza** que el servidor esté listo
para queries ni que la autenticación funcione: durante el arranque temporal puede
registrar `Access denied` y aun así devolver éxito. En consecuencia, un Pod marcado
Ready por ese ping podía fallar en el primer `INSERT`. Un `SELECT 1` por TCP comprueba
conjuntamente conexión, autenticación y capacidad de ejecutar SQL. Las variables se
expanden dentro del propio Pod y su valor nunca se imprime.

---

## 4. Guardar la identidad inicial de Pod, PVC y PV

```bash
POD_UID_BEFORE=$(kubectl -n taskflow-storage get pod mariadb-0 -o jsonpath='{.metadata.uid}')
PVC_UID_BEFORE=$(kubectl -n taskflow-storage get pvc data-mariadb-0 -o jsonpath='{.metadata.uid}')
PV_NAME_BEFORE=$(kubectl -n taskflow-storage get pvc data-mariadb-0 -o jsonpath='{.spec.volumeName}')
PV_UID_BEFORE=$(kubectl get pv "$PV_NAME_BEFORE" -o jsonpath='{.metadata.uid}')

printf 'Pod UID: %s\nPVC UID: %s\nPV: %s, UID: %s\n' \
  "$POD_UID_BEFORE" "$PVC_UID_BEFORE" "$PV_NAME_BEFORE" "$PV_UID_BEFORE"
kubectl get pv "$PV_NAME_BEFORE"
```

Estos UID no son credenciales. Guardarlos permite distinguir un objeto reutilizado de
otro objeto nuevo que casualmente tenga el mismo nombre.

---

## 5. Crear `taskflow.persistence_demo` e insertar un valor

Esta función pasa el SQL como argumento y ejecuta el cliente dentro de `mariadb-0`.
`MYSQL_PWD` toma el valor de `MARIADB_ROOT_PASSWORD` **dentro del Pod**; el script no
recibe ni imprime la contraseña.

```bash
mariadb_query() {
  local sql="$1"
  kubectl -n taskflow-storage exec mariadb-0 -- sh -c \
    'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb --host=127.0.0.1 --protocol=TCP --user=root --batch --skip-column-names --execute="$1"' \
    sh "$sql"
}

esperar_select_1() { # $1 = timeout total en segundos
  local deadline=$((SECONDS + $1))
  while (( SECONDS < deadline )); do
    if mariadb_query "SELECT 1;" >/dev/null 2>&1; then
      return 0
    fi
    sleep 3
  done
  return 1
}

# No ejecutes el CREATE/INSERT hasta que este polling haya terminado con éxito.
esperar_select_1 120 || { echo "MariaDB todavía no acepta queries por TCP" >&2; exit 1; }
DEMO_VALUE="persistencia-$(date +%s)-$$"
mariadb_query "CREATE DATABASE IF NOT EXISTS taskflow; CREATE TABLE IF NOT EXISTS taskflow.persistence_demo (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, valor VARCHAR(100) NOT NULL); INSERT INTO taskflow.persistence_demo (valor) VALUES ('$DEMO_VALUE');"

VALUE_BEFORE=$(mariadb_query "SELECT valor FROM taskflow.persistence_demo WHERE valor = '$DEMO_VALUE' ORDER BY id DESC LIMIT 1;")
[[ "$VALUE_BEFORE" == "$DEMO_VALUE" ]] && echo "Insert y lectura inicial correctos: $VALUE_BEFORE"
```

El polling de `SELECT 1` es una segunda barrera deliberada: aunque las sondas ya usan
un query real, espera hasta 120 s a que el servidor definitivo acepte autenticación y
SQL por TCP antes del primer `CREATE/INSERT`. Todos los queries del laboratorio usan
`--host=127.0.0.1 --protocol=TCP`, también las lecturas posteriores.

`CREATE DATABASE IF NOT EXISTS` y `CREATE TABLE IF NOT EXISTS` hacen que la respuesta se
pueda repetir sobre un PVC ya inicializado; cada ejecución inserta un valor nuevo.

---

## 6. Borrar solamente el Pod y esperar su recreación

No borres el StatefulSet, el Service, el PVC ni el PV. La prueba consiste en perder el
Pod y conservar el almacenamiento:

```bash
kubectl -n taskflow-storage delete pod mariadb-0 --wait=true --timeout=120s
```

El controlador vuelve a crear el nombre estable `mariadb-0`. Esperá hasta observar un
UID distinto y luego que esa nueva instancia esté Ready:

```bash
POD_UID_AFTER=""
deadline=$((SECONDS + 120))
while (( SECONDS < deadline )); do
  POD_UID_AFTER=$(kubectl -n taskflow-storage get pod mariadb-0 \
    -o jsonpath='{.metadata.uid}' 2>/dev/null || true)
  [[ -n "$POD_UID_AFTER" && "$POD_UID_AFTER" != "$POD_UID_BEFORE" ]] && break
  sleep 2
done
[[ -n "$POD_UID_AFTER" && "$POD_UID_AFTER" != "$POD_UID_BEFORE" ]]

kubectl -n taskflow-storage wait --for=condition=Ready pod/mariadb-0 --timeout=300s
kubectl -n taskflow-storage rollout status statefulset/mariadb --timeout=300s
printf 'UID anterior: %s\nUID nuevo: %s\n' "$POD_UID_BEFORE" "$POD_UID_AFTER"
```

El nombre se mantiene, pero el UID cambia: eso demuestra que es un Pod nuevo, no sólo
un contenedor reiniciado dentro del mismo Pod.

---

## 7. Comprobar mismo PVC/PV y persistencia del dato

```bash
PVC_UID_AFTER=$(kubectl -n taskflow-storage get pvc data-mariadb-0 -o jsonpath='{.metadata.uid}')
PV_NAME_AFTER=$(kubectl -n taskflow-storage get pvc data-mariadb-0 -o jsonpath='{.spec.volumeName}')
PV_UID_AFTER=$(kubectl get pv "$PV_NAME_AFTER" -o jsonpath='{.metadata.uid}')

[[ "$PVC_UID_AFTER" == "$PVC_UID_BEFORE" ]]
[[ "$PV_NAME_AFTER" == "$PV_NAME_BEFORE" ]]
[[ "$PV_UID_AFTER" == "$PV_UID_BEFORE" ]]

VALUE_AFTER=$(mariadb_query "SELECT valor FROM taskflow.persistence_demo WHERE valor = '$DEMO_VALUE' ORDER BY id DESC LIMIT 1;")
[[ "$VALUE_AFTER" == "$DEMO_VALUE" ]] && echo "Dato íntegro tras recrear el Pod: $VALUE_AFTER"

kubectl -n taskflow-storage get statefulset,pod,pvc -o wide
kubectl get pv "$PV_NAME_AFTER" \
  -o jsonpath='{.spec.persistentVolumeReclaimPolicy}{"\n"}'
```

La respuesta ejecutable consulta el dato con polling durante 90 s después de readiness,
para no depender de un único intento.

### Verificaciones finales esperadas

| Objeto o dato | Después de borrar `mariadb-0` |
|---|---|
| Nombre del Pod | `mariadb-0` (estable) |
| UID del Pod | **distinto** |
| PVC | `data-mariadb-0`, **mismo UID** |
| PV | **mismo nombre y UID** |
| StatefulSet | `readyReplicas: 1` |
| Valor insertado | exactamente el mismo |

---

## 8. Por qué sobrevive el dato

### Identidad estable del StatefulSet

Un Deployment no asigna ordinales estables a sus Pods. El StatefulSet sí: `mariadb-0`
conserva nombre, ordinal y asociación con su PVC. Junto con el Service headless puede
usar un DNS estable como
`mariadb-0.mariadb.taskflow-storage.svc.cluster.local`. La estabilidad del nombre no
implica estabilidad del UID: al borrar el Pod, el UID correctamente cambia.

### PVC no es lo mismo que PV

- **PVC (`PersistentVolumeClaim`):** solicitud namespaced de almacenamiento. En este
  lab pide 1 Gi y queda vinculada a un PV.
- **PV (`PersistentVolume`):** recurso del clúster que representa el almacenamiento
  real. El aprovisionador de la StorageClass lo crea dinámicamente y lo enlaza al PVC.
- **Montaje:** el Pod nuevo vuelve a montar ese PVC en `/var/lib/mysql`; por eso la base
  no depende del filesystem descartable del contenedor.

### Reclaim `Delete` y backups

Con `persistentVolumeReclaimPolicy: Delete`, borrar el **PVC** hace que el
aprovisionador elimine también el PV y el volumen subyacente. Borrar sólo el Pod no lo
hace. Si la política fuera `Retain`, al borrar el PVC el PV quedaría normalmente
`Released` y requeriría tratamiento administrativo.

> Un PVC conserva datos ante recreaciones, pero **no reemplaza un backup**. No protege
> frente a borrado del PVC, corrupción lógica, pérdida del volumen o desastres del
> clúster. Una base real necesita backups probados y procedimientos de restauración.

---

## 9. Respuesta automática y errores comunes

```bash
bash 03/soluciones/09_lab_mariadb_statefulset_y_pvc.answers.sh
```

La respuesta ejecuta el setup si faltan manifiestos, crea el Secret sin escribirlo en
disco, guarda los UID, inserta y verifica el dato, borra sólo `mariadb-0` y ejecuta
checks finales de identidad y persistencia. Nunca imprime las contraseñas.

| Problema | Causa probable | Revisión |
|---|---|---|
| PVC `Pending` | No hay StorageClass default o no hay aprovisionador | `get sc`, `describe pvc data-mariadb-0` |
| PVC no queda `Bound` | Modo/capacidad no soportados o recursos insuficientes | Eventos del PVC y del aprovisionador |
| Pod nunca pasa startup | Imagen descargando, inicialización lenta o credenciales inconsistentes | `describe pod mariadb-0` y logs, sin imprimir Secret |
| `mariadb-0` no aparece tras borrarlo | StatefulSet ausente o eventos del controlador | `get statefulset` y eventos del namespace |
| El dato no aparece | Se borró el PVC, cambió el PV o se consultó otra base | Comparar UID y repetir el `SELECT` con polling |
| Queda un PV `Released` en cleanup | Reclaim distinta de `Delete` | Revisión manual del administrador; no borrar PVs ajenos |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 03/soluciones/09_lab_mariadb_statefulset_y_pvc.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 03 09_lab_mariadb_statefulset_y_pvc
```

## 10. Limpieza

```bash
bash 03/cleanup/09_lab_mariadb_statefulset_y_pvc.cleanup.sh
```

El cleanup muestra el PVC y únicamente el PV cuyo `claimRef` coincide exactamente con
`taskflow-storage/data-mariadb-0`. Luego borra el namespace (incluidos StatefulSet,
Secret y PVC) y `/tmp/lab-k8s-storage`, espera la finalización y, si la política era
`Delete`, hace polling hasta que el PV asociado desaparezca.

No ejecuta `kubectl delete pv`: nunca borra PVs ajenos ni fuerza la desaparición de un
PV retenido. Si el aprovisionador no completa `Delete`, lo informa y devuelve error.
