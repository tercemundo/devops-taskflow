# Guion — `12_lab_mariadb_statefulset_y_pvc` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio doce: bases de datos con identidad y persistencia. El objetivo
es montar MariaDB como se debe en Kubernetes: con un volumen propio que
sobrevive al Pod, un servicio sin balanceo que la deja alcanzable por nombre
estable, y credenciales que no viajan en el manifiesto. También veremos
qué puede salir mal cuando un PersistentVolume y un PersistentVolumeClaim
no se bindean.

## 2. La solución paso a paso

La solución crea el namespace y el secreto con los valores ocultos, después
el servicio sin balanceo, el estado conjunto con su reclamo de volumen. El
servicio sin balanceo es la pieza que muchos pasan por alto: no reparte
cargas entre direcciones, sino que devuelve el registro completo de los
Pods, de modo que la base siempre se alcanza por el mismo nombre dentro del
clúster, sin importar en qué nodo haya caído.

Esperamos a que la base responda por el camino de red, y esa espera tiene
sentido: un estado conjunto levanta las réplicas en orden, y recién cuando
la primera responde seguimos. Creamos la tabla e insertamos un dato, que es
la prueba de que la base está viva y aceptando escritura.

Para probar la persistencia, borramos sólo el primer Pod y esperamos su
recreación. Mientras tanto el sistema hace su trabajo: el reclamo de volumen
sigue ligado al mismo almacenamiento, y el Pod nuevo vuelve con el mismo
nombre y la misma identidad dentro del conjunto.

Después, mostramos los problemas típicos de binding entre PV y PVC: rutas
equivocadas en el hostPath, selectores de etiquetas que no coinciden,
capacidad insuficiente, modos de acceso incompatibles (ReadWriteOnce vs
ReadWriteMany), y el caso especial de SELinux o AppArmor: si el nodo tiene
SELinux en enforcing, el contexto de seguridad del volumen debe permitir el
acceso del contenedor; lo mismo con AppArmor, donde el perfil del contenedor
necesita permisos de montaje sobre la ruta del host. En entornos gestionados
esto suele resolverse con StorageClasses y provisioners dinámicos, pero en
clústeres bare-metal hay que revisar contextos y labels a mano.

## 3. Verificación y cierre

Las verificaciones confirman que el Pod se recreó con el mismo reclamo y el
mismo volumen, y que el dato sobrevivió al borrado: leerlo después de la
recreación es la prueba definitiva de que los datos viven fuera del
contenedor. La limpieza borra el namespace, y con él el reclamo; si el
reclamo se borra, la política del almacenamiento decide qué pasa con el
volumen. En el próximo laboratorio vemos auto-escalado horizontal con HPA.
