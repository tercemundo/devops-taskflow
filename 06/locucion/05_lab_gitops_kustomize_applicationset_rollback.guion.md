# Guion — Lab 05: Kustomize, ApplicationSet y rollback por Git

## 1. Por qué Kustomize y estructura de overlays

Kustomize es una alternativa a Helm para gestionar configuraciones
multiples. En lugar de usar templates con variables, Kustomize toma
manifiestos YAML existentes y aplica parches de forma declarativa. La
ventaja es que los manifiestos base siguen siendo YAML válido de
Kubernetes, sin sintaxis de template. En este lab construimos un base
con los manifiestos comunes y overlays para cada entorno: dev y prod.
Cada overlay tiene un kustomization.yaml que referencia al base y aplica
transformaciones: namespace diferente, sufijo al nombre, y parches
específicos como el número de réplicas. Los patches modifican campos
específicos de forma segura, sin duplicar manifiestos.

## 2. ApplicationSet: un generador, N Applications

ApplicationSet es un recurso de ArgoCD que genera múltiples Application
a partir de una plantilla. En lugar de crear una Application manualmente
para cada entorno, definimos un generador que produce una Application
por cada overlay disponible. Esto es poderoso cuando tienes muchos
entornos: dev, staging, prod, customer-a, customer-b. El ApplicationSet
automatiza la creación y mantenimiento de todas las Applications desde
una sola definición.

## 3. Ciclo: cambio bueno, cambio roto, rollback y limpieza

Ejecutamos el ciclo completo de GitOps. Primero hacemos un cambio bueno:
modificamos el número de réplicas en el overlay de dev y hacemos push.
ArgoCD detecta el cambio y hace sync automáticamente. Después hacemos
un cambio roto: modificamos algo que rompe el despliegue. ArgoCD detecta
el error y reporta la Application como degraded. Para hacer rollback,
revertimos el commit en Git con git revert. ArgoCD detecta el revert y
vuelve al estado anterior. Esto demuestra que Git es la fuente de verdad
y el rollback es simplemente un revert en Git. El cleanup elimina los
namespaces y el ApplicationSet.
