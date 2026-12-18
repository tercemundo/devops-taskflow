# Guion — Lab 04: GitOps con ArgoCD, sync, drift y self-heal

## 1. Qué es GitOps e instalación de ArgoCD

GitOps es un patrón donde Git es la única fuente de verdad para la
infraestructura. En lugar de aplicar manifiestos manualmente con
kubectl apply, definimos el estado deseado en un repositorio Git y una
herramienta como ArgoCD asegura que el cluster converge a ese estado.
La diferencia clave es el modelo push vs pull: con kubectl apply hacemos
push, con GitOps el cluster hace pull.

Instalamos ArgoCD en el namespace taskflow-argocd sin el componente
server para simplificar. El punto crítico es la conectividad: ArgoCD
debe poder alcanzar el repo de Gitea. Como ambos corren en Docker, usamos
la IP del gateway de la red Docker para que ArgoCD pueda hacer clone del
repositorio.

## 2. La Application y el self-heal

El manifiesto clave es la Application. Define el repo Git, el path
dentro del repo, el destino en el cluster, y la política de sync.
La política sync determina cuándo ArgoCD aplica cambios: automático con
self-heal, o manual. El self-heal es el corazón de GitOps: si alguien
hace kubectl apply manualmente y cambia un recurso, ArgoCD detecta el
drift y lo revierte al estado definido en Git. Esto garantiza que el
cluster siempre coincida con lo que dice Git.

## 3. Ciclo GitOps: sync, drift, self-heal y limpieza

Ejecutamos el ciclo completo. Primero sync: ArgoCD clona el repo y
aplica los manifiestos. Después provocamos drift: modificamos un
recurso directamente en el cluster con kubectl set image. ArgoCD detecta
el cambio, y con self-heal activo, lo revierte automáticamente.
Verificamos que la imagen vuelve al valor original. Esto demuestra que
el cluster converge al estado de Git sin intervención manual. El cleanup
elimina la Application y el namespace de ArgoCD con el token correspondiente.
