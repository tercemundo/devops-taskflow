# Lab 00 — Helm: intro, parametrización básica y repo OCI en Gitea

## Objetivo

Entender **qué es Helm** (el package manager de Kubernetes), practicar la
**parametrización** de charts (values, `--set`, precedencia) y **publicar**
un chart en el **registry OCI de Gitea**.

## ¿Qué es Helm?

Helm es el "apt de Kubernetes". Permite:

- **Empaquetar** manifiestos de k8s en un *chart* versionado
- **Parametrizar** con `values.yaml` (una sola plantilla → múltiples entornos)
- **Instalar/desactualizar/rollback** con un solo comando (`helm install`)
- **Distribuir** charts en un repositorio (HTTP o OCI registry)

### Anatomía de un chart

```
mi-chart/
├── Chart.yaml          # Metadata: nombre, versión, tipo
├── values.yaml         # Valores por defecto (el "input" del chart)
├── README.md           # Documentación
├── templates/          # Plantillas Go template (renderizan a YAML)
│   ├── deployment.yaml
│   ├── service.yaml
│   └── _helpers.tpl    # Funciones helper reutilizables
└── charts/             # Subcharts (dependencias)
```

### Parametrización: precedencia de values

Helm resuelve los valores de esta forma (de menor a mayor prioridad):

1. `values.yaml` del chart (defaults)
2. `-f valores-extra.yaml` (archivo externo)
3. `--set clave=valor` (inline, máxima prioridad)

```bash
# defaults
helm install app ./chart

# override con archivo
helm install app ./chart -f valores-prod.yaml

# override inline (máxima prioridad)
helm install app ./chart --set replicas=5 --set image.tag=v2
```

### Registry OCI

Los charts se pueden publicar como **paquetes OCI** (estándar de contenedores).
Gitea soporta OCI push/pull nativamente:

```bash
# Empaquetar
helm package ./chart

# Publicar
helm push mi-chart-0.1.0.tgz oci://localhost:3000/taskflow --plain-http

# Descargar
helm pull oci://localhost:3000/taskflow/mi-chart --plain-http --version 0.1.0
```

## Arquitectura del lab

```
┌─────────────────────────────────────────────────┐
│  Escenario: /tmp/lab-infra-helm-intro          │
│                                                 │
│  chart/                                         │
│  ├── Chart.yaml        ← corregir type: app     │
│  ├── values.yaml       ← defaults               │
│  ├── values-extra.yaml ← override para -f       │
│  └── templates/        ← ConfigMap renderizado  │
│                                                 │
│  state/                                         │
│  ├── saludo-0.1.0.tgz  ← package output         │
│  └── pull/             ← pull output            │
└─────────────────────────────────────────────────┘
         │
         │ helm push --plain-http
         ▼
┌─────────────────────────────────────────────────┐
│  Gitea OCI Registry                            │
│  oci://localhost:3000/taskflow/saludo:0.1.0    │
└─────────────────────────────────────────────────┘
```

## Pasos del ejercicio

1. **Corregir** `Chart.yaml` (agregar `type: application`)
2. **`helm lint`** — verificar sintaxis
3. **`helm template`** — renderizar con defaults, `--set` y `-f`
4. **Precedencia** — `--set` > `-f` > defaults
5. **`helm install`** — desplegar en namespace dedicado
6. **`helm package`** + **`helm push`** — publicar en OCI
7. **`helm pull`** — round-trip (descargar y verificar)
8. **`helm show chart`** — verificar metadata remota
9. **Cleanup** — desinstalar, borrar namespace y directorio

## Comandos clave

```bash
# Verificar chart
helm lint ./chart
helm template ./chart --debug

# Instalar
helm install mi-saludo ./chart -n taskflow-helm-intro --create-namespace

# Publicar en OCI
helm package ./chart
helm push saludo-0.1.0.tgz oci://localhost:3000/taskflow --plain-http

# Descargar
helm pull oci://localhost:3000/taskflow/saludo --plain-http --version 0.1.0

# Verificar
helm show chart oci://localhost:3000/taskflow/saludo --plain-http --version 0.1.0

# Cleanup
helm uninstall mi-saludo -n taskflow-helm-intro
kubectl delete ns taskflow-helm-intro
```

## Puntos de aprendizaje

1. **Helm es el package manager de k8s** — charts versionados y parametrizables
2. **Precedencia de values**: defaults < `-f archivo` < `--set`
3. **Templates Go** — `{{ .Values.x }}`, `{{ .Release.Name }}`, pipes
4. **Registry OCI** — push/pull de charts como paquetes de contenedores
5. **`--plain-http`** — necesario para Gitea sin TLS
6. **Round-trip** — verificar que el .tgz publicado es idéntico al local

## Requisitos previos

- Helm en el PATH (`export PATH=/home/devops/devops-taskflow-tools/bin:$PATH`)
- kubectl + kubeconfig válido
- Stack Gitea arriba (para OCI push)

## Ejecución

```bash
# Generar escenario
bash 06/scripts/00_helm_intro_y_repo.sh

# Ejecutar respuesta
bash 06/soluciones/00_helm_intro_y_repo.answers.sh

# Cleanup
bash 06/cleanup/00_helm_intro_y_repo.cleanup.sh
```

## Notas

- El lab NO toca otros namespaces ni el stack de Gitea
- El registry OCI usa `--plain-http` (Gitea sin TLS)
- El cleanup es opt-in para el paquete OCI (`--yes`)
