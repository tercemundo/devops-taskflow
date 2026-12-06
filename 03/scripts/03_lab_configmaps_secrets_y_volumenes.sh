#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-config-secrets"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > configmap-app.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: taskflow-config
  namespace: taskflow-cfg
data:
  APP_ENV: "production"
  AUDIT_URL: "http://audit-worker:8001"
  app.ini: |
    [database]
    pool_size = 15
    timeout = 30
EOF

cat << 'EOF' > pod-consumer.yaml
apiVersion: v1
kind: Pod
metadata:
  name: taskflow-env-demo
  namespace: taskflow-cfg
spec:
  containers:
    - name: app
      image: busybox:1.36
      command: ["sh", "-c", "env && cat /etc/taskflow/app.ini && sleep 3600"]
      # Inyeccion como variables de entorno desde ConfigMap y Secret
      envFrom:
        - configMapRef:
            name: taskflow-config
      env:
        - name: DB_PASSWORD
          valueFrom:
            secretKeyRef:
              name: mariadb-secret
              key: password
      # Inyeccion como archivo montado en volumen
      volumeMounts:
        - name: config-vol
          mountPath: /etc/taskflow
          readOnly: true
  volumes:
    - name: config-vol
      configMap:
        name: taskflow-config
        items:
          - key: app.ini
            path: app.ini
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (ConfigMaps, Secrets e Inyeccion de Variables/Archivos):"
echo "1. Crea el namespace: kubectl create ns taskflow-cfg"
echo "2. Crea el Secret de MariaDB de forma imperativa (sin guardarlo en YAML plano):"
echo "   kubectl -n taskflow-cfg create secret generic mariadb-secret --from-literal=password='S3cr3tP@ss2026'"
echo "3. Aplica configmap-app.yaml y pod-consumer.yaml."
echo "4. Revisa los logs del Pod para verificar las variables inyectadas y el archivo montado:"
echo "   kubectl -n taskflow-cfg logs taskflow-env-demo"
echo "5. Modifica 'pool_size = 50' en el ConfigMap, espera ~60s y comprueba dentro del Pod"
echo "   que /etc/taskflow/app.ini se actualiza en caliente sin reiniciar el Pod."
echo "================================================================="
