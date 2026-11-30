# Laboratorio Integrador: De Docker Compose a Microservicios en Kubernetes (Kind) y Helm

## Objetivo
Migrar la arquitectura monolítica modular (`frontend` + `backend-api` + `mariadb`) hacia un clúster Kubernetes en Debian utilizando **Kind**, incorporando un segundo microservicio (`audit-worker`), gestión segura de secretos, probes de salud e **Ingress**.

---

## Paso 1: Crear Clúster Kind Multi-Nodo con soporte Ingress
Crea `kind-cluster.yaml`:
```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      - containerPort: 80
        hostPort: 80
        protocol: TCP
  - role: worker
  - role: worker
```
Ejecuta:
```bash
kind create cluster --name taskflow --config kind-cluster.yaml
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml
```

## Paso 2: Cargar imágenes locales en Kind
```bash
docker build -t taskflow-api:1.0 ./backend-api
docker build -t taskflow-audit:1.0 ./audit-worker
docker build -t taskflow-web:1.0 ./frontend

kind load docker-image taskflow-api:1.0 taskflow-audit:1.0 taskflow-web:1.0 --name taskflow
```

## Paso 3: Desplegar MariaDB con PersistentVolumeClaim y Secret
1. Crea el namespace: `kubectl create ns taskflow`
2. Crea el Secret:
```bash
kubectl -n taskflow create secret generic db-credentials \
  --from-literal=MARIADB_ROOT_PASSWORD=rootsecret \
  --from-literal=MARIADB_DATABASE=taskflow \
  --from-literal=MARIADB_USER=taskuser \
  --from-literal=MARIADB_PASSWORD=taskpass
```
3. Despliega el `StatefulSet` o `Deployment` de MariaDB montando `/var/lib/mysql` en un PVC de `2Gi`.

## Paso 4: Desplegar Microservicios (backend-api + audit-worker)
* Configura en `backend-api` la variable de entorno `AUDIT_URL=http://audit-worker:8001` mediante un `ConfigMap`.
* Añade `readinessProbe` en `/health/ready` y `livenessProbe` en `/health/live`.
* Define `resources.requests` (`cpu: 100m, memory: 128Mi`) y `resources.limits` (`cpu: 300m, memory: 256Mi`).

## Paso 5: Exponer vía Ingress
Configura `/etc/hosts` en tu Debian (`127.0.0.1 taskflow.local`) y crea un recurso `Ingress` enrutando `/` al servicio `frontend` (puerto 8080).

## Criterio de Validación
Al crear una tarea en `http://taskflow.local`, verifica con `kubectl -n taskflow logs -l app=audit-worker` que el microservicio de auditoría recibió el evento JSON desde `backend-api`.
