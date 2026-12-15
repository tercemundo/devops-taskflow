#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-storage"
EXPECTED_WORK_DIR="/tmp/lab-k8s-storage"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat <<'EOF' > mariadb-service.yaml
apiVersion: v1
kind: Service
metadata:
  name: mariadb
  namespace: taskflow-storage
  labels:
    app: mariadb
spec:
  clusterIP: None
  selector:
    app: mariadb
  ports:
    - name: mysql
      protocol: TCP
      port: 3306
      targetPort: 3306
EOF

cat <<'EOF' > mariadb-statefulset.yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: mariadb
  namespace: taskflow-storage
  labels:
    app: mariadb
spec:
  serviceName: mariadb
  replicas: 1
  selector:
    matchLabels:
      app: mariadb
  template:
    metadata:
      labels:
        app: mariadb
    spec:
      containers:
        - name: mariadb
          image: mariadb:11.4
          ports:
            - name: mysql
              containerPort: 3306
          env:
            - name: MARIADB_ROOT_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: mariadb-secret
                  key: root-password
            - name: MARIADB_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: mariadb-secret
                  key: password
            - name: MARIADB_DATABASE
              value: taskflow
            - name: MARIADB_USER
              value: taskflow
          startupProbe:
            exec:
              command:
                - sh
                - -c
                - 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb --host=127.0.0.1 --protocol=TCP --user=root --batch --skip-column-names --execute="SELECT 1"'
            periodSeconds: 5
            timeoutSeconds: 3
            failureThreshold: 60
          readinessProbe:
            exec:
              command:
                - sh
                - -c
                - 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb --host=127.0.0.1 --protocol=TCP --user=root --batch --skip-column-names --execute="SELECT 1"'
            periodSeconds: 5
            timeoutSeconds: 3
            failureThreshold: 3
          volumeMounts:
            - name: data
              mountPath: /var/lib/mysql
  volumeClaimTemplates:
    - metadata:
        name: data
        labels:
          app: mariadb
      spec:
        accessModes:
          - ReadWriteOnce
        # Sin storageClassName: usa la StorageClass marcada como default.
        resources:
          requests:
            storage: 1Gi
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (MariaDB, StatefulSet, Service headless y PVC):"
echo "1. Crea taskflow-storage y el Secret imperativo mariadb-secret con root-password y password."
echo "   Usa valores ficticios en variables; no imprimas ni guardes sus valores en YAML."
echo "2. Aplica mariadb-service.yaml y mariadb-statefulset.yaml; espera StatefulSet y Pod Ready."
echo "3. Guarda UID del Pod, del PVC data-mariadb-0 y de su PV."
echo "4. Espera con polling que SELECT 1 por TCP funcione; luego crea taskflow.persistence_demo e inserta un valor."
echo "5. Borra SOLAMENTE el Pod mariadb-0 y espera a que el StatefulSet lo recree."
echo "6. Verifica UID nuevo de Pod, MISMO PVC/PV y persistencia del dato."
echo "No borres el PVC: volumeClaimTemplates no reconstruye datos eliminados manualmente."
echo "================================================================="
