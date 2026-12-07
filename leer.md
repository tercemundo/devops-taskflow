# Leer antes de repetir el curso

Tres cosas que cuestan tiempo si no las sabés antes. Las tres salieron al
correr el curso entero en una VM real, no son previsiones teóricas.

---

## 1. `LC_ALL=C.UTF-8` en toda corrida remota

**Qué pasa:** Ansible falla con `unsupported locale setting` y el lab muere
antes de arrancar.

**Por qué:** el locale del equipo desde el que te conectás por SSH es
`es_AR.UTF-8`, y `sshd` lo reenvía al host remoto. Ese locale **no existe en
la VM**, así que cualquier proceso que lo herede (Ansible sobre todo) se niega
a arrancar.

**Qué hacer:** fijar el locale y desasignar las variables que Arranca Ansible
pide:

```bash
export LC_ALL=C.UTF-8 LANG=C.UTF-8
unset LC_NUMERIC LC_TIME LC_MONETARY LC_PAPER LC_NAME LC_ADDRESS \
      LC_TELEPHONE LC_MEASUREMENT LC_IDENTIFICATION LC_CTYPE LC_COLLATE
```

Los scripts del curso (`run-modulo.sh`, `record-modulo.sh`, los labs del 05)
ya lo hacen solos. El problema aparece cuando corrés algo **a mano** desde tu
terminal o por `ssh 'comando'`.

---

## 2. Los módulos `06` y `08` son acumulativos

**Qué pasa:** el lab siguiente falla acusándote a vos: por ejemplo
`falta deployment/backend-api: ¿corriste el lab 03?`, cuando en realidad
fue el runner el que borró el stack.

**Por qué:** los ejercicios de un módulo se apoyan unos en otros. En el `08`:

| Lab | Construye | Necesita |
|---|---|---|
| 03 | despliega el stack en `taskflow-app` | — |
| 04 | le publica el Ingress | el stack del 03 |
| 05 | lo empaqueta en Helm | los recursos del 03 adoptados |

Si limpiás entre uno y otro, el siguiente se queda sin la base que espera.
Lo mismo vale para el `06` con ArgoCD y Kustomize.

**Qué hacer:** no limpies entre labs de un módulo acumulativo. El runner ya
lo tiene resuelto — limpia **una vez al principio y otra al final**, nunca en
el medio:

```bash
bash scripts/run-modulo.sh 08       # 06 y 08 corren en secuencia por defecto
bash scripts/run-modulo.sh 08 --keep # deja el módulo montado al terminar
bash scripts/run-modulo.sh 08 --no-seq  # sólo para depurar un lab suelto
```

Para desarmar un módulo entero al terminar de practicar, usá el limpia en
orden inverso (desarma primero lo último construido):

```bash
bash scripts/cleanup_total-mod.sh --dry-run
bash scripts/cleanup_total-mod.sh 08 --si
```

---

## 3. Promtail necesita los límites de inotify del host

**Qué pasa:** los pods de Promtail entran en `CrashLoopBackOff` con

```
error creating promtail: failed to make file target manager: too many open files
```

**Por qué:** Promtail taylea los logs de **todos** los pods del clúster y
cada archivo abierto consume un file descriptor de inotify. El límite por
defecto de Debian no alcanza con los contenedores del curso.

**Qué hacer:**

```bash
sudo sysctl -w fs.inotify.max_user_instances=1024 \
             fs.inotify.max_user_watches=1048576
```

`setup-debian.sh` con `WITH_MONITORING=1` ya lo hace antes de instalar
Promtail. **Si instalás el stack a mano** (helm upgrade suelto), acordate:
sin esto Promtail muere aunque el chart esté bien configurado.

---

## Cómo verificar que todo quedó bien

```bash
bash scripts/run-modulo.sh 03       # valida los labs de un módulo
bash scripts/cleanup_total-mod.sh --dry-run
```

Los módulos 01–09 deben cerrar en verde. El 09 necesita el stack de
observabilidad (`WITH_MONITORING=1`), que instala Prometheus, Grafana,
Alertmanager, Loki, Tempo y Promtail: unos 1.6 GiB de RAM y 1.5 GB de
imágenes.

---

## Si algo falla igual

**`ImagePullBackOff` en el módulo 08**
El registry no está alcanzable desde los nodos. Corré el lab 00 del `08`:
conecta el registry a la red `k3d-tf-lab`, le pone el alias DNS que usan los
manifiestos y configura `certs.d`.

**Un lab falla y el anterior había funcionado**
Los labs de un módulo se encadenan: si limpiaste el módulo entre uno y otro,
el siguiente se quedó sin la base. Corré el módulo completo con
`bash scripts/run-modulo.sh 08`.

**El puerto de un port-forward ya estaba tomado**
Los labs comparten máquina. `08/03` y `08/04` buscan un puerto libre
(`free_port`) y verifican que el proceso del port-forward siga vivo antes de
consultar; sin esa verificación el `curl` responde contra el servidor de otro
lab y parece un error del ejercicio.

**La ruta `/audit/...` del 08 responde 404**
Traefik tarda uno o dos segundos en cargar el Ingress y su Middleware
recién creados. Esperá y volvé a consultar antes de darlo por roto.
