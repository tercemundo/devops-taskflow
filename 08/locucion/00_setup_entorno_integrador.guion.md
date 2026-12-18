## 1. Verificación del entorno
El laboratorio cero no despliega nada: valida que todo esté listo antes de arrancar el proyecto integrador. Comprueba la toolchain completa: Docker, kubectl, Helm, k3d, curl y Python 3. Verifica que el clúster k3d `tf-lab` responde y que existe el ingressClass `traefik`, indispensable para exponer servicios. Confirma que el registry local en `127.0.0.1:5000` está accesible y lista sus repositorios.

## 2. Registry alcanzable desde los nodos
El registry vive fuera del clúster. Los nodos de k3d están en la red `k3d-tf-lab` y no ven `127.0.0.1:5000` del host. El script hace tres pasos aditivos sin recrear el clúster: conecta el contenedor del registry a la red `k3d-tf-lab` con el alias DNS `taskflow-cicd-registry` que esperan los manifiestos, configura `containerd` en cada nodo con `certs.d/hosts.toml` para que acepte HTTP plano, y valida un pull real con `crictl` desde el nodo server. Si el registry no está en Docker o la red tiene otro nombre, avisa y continúa: el lab 02 creará las imágenes.

## 3. Entorno listo
Al terminar, el clúster tiene Traefik, el registry es resoluble como `taskflow-cicd-registry:5000` desde cualquier pod, y el namespace `taskflow-app` está reservado. El siguiente paso es el Lab 01: CI con Gitea Actions.