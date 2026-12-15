# Guion — `10_lab_pods_basicos` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video y a un bloque del `.md`.

## 1. Qué vamos a ver

Laboratorio diez: pods básicos. El objetivo de este video es entender qué
tiene de distinto un pod suelto frente a un pod que tiene un controlador
detrás. Primero generamos el escenario: se crea un namespace propio para el
ejercicio, aislado del resto del curso, junto con los manifiestos del
namespace y del primer pod.

## 2. Crear el pod

Aplicamos los manifiestos y el pod aparece en la lista del namespace. Fijate
en las columnas: cantidad lista, estado y reinicios. Al recién creado lo vemos
en fase de asignación, y en cuanto el scheduler elige un nodo y el kubelet
arranca el contenedor, pasa a estar corriendo. Después miramos el detalle:
nodo, dirección IP, imagen, política de imágenes y los recursos pedidos,
cincuenta milisegundos de CPU y sesenta y cuatro megas de memoria.

## 3. El describe: el primer comando de diagnóstico

El describe es lo primero que se consulta ante un pod que no arranca. Junta la
identidad del pod, su estado, las condiciones de disponibilidad y, al final,
los eventos. Miramos también los eventos ordenados por tiempo: ahí está la
historia completa del pod, desde que fue asignado al nodo hasta que el
contenedor arrancó.

## 4. El pod no se auto-repara

Ahora viene la idea central del laboratorio. Un pod sin un controlador detrás
es desechable: nadie lo vigila, nadie lo cuenta, nadie lo reemplaza. Lo
borramos, esperamos unos segundos y volvemos a listar los pods del namespace:
no volvió. Esa es la diferencia que después vamos a ver con los deployments,
que sí tienen un controlador reponiendo la cantidad deseada.

## 5. La respuesta auto-verificable

Ahora corremos la respuesta ejecutable del curso. Cada paso imprime un
chequeo con el valor esperado contra el valor real, y al final se ve el
resultado en verde: todas las verificaciones pasaron. Un verde acá no es una
impresión bonita: es la confirmación automática de que cada punto del lab
está como debe estar.

## 6. Limpieza y cierre

Cerramos con la limpieza: borramos el namespace con todo lo que tenía adentro
y el directorio temporal del escenario, dejando el entorno exactamente como
estaba antes del ejercicio. Resumiendo lo que vimos: un namespace aislado, un
pod suelto que se puede inspeccionar con describe y con los eventos, y la
confirmación de que nadie lo reemplaza si se borra. Si querés repetir el
ejercicio, generá el escenario de nuevo con el script del laboratorio y volvé
a correr la respuesta auto-verificable hasta tener todo en verde. En el
próximo video vemos el ciclo de vida completo del pod: sus fases, sus
reinicios y el famoso estado de reinicio exponencial.
