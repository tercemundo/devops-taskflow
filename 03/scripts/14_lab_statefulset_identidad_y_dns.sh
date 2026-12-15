#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-sts"
EXPECTED_WORK_DIR="/tmp/lab-k8s-sts"
NS="taskflow-sts"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > ns.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-sts
  labels:
    curso: devops-taskflow
EOF

cat << 'EOF' > service-headless.yaml
apiVersion: v1
kind: Service
metadata:
  name: web-headless
  namespace: taskflow-sts
  labels:
    app: web-sts
spec:
  clusterIP: None
  selector:
    app: web-sts
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF

cat << 'EOF' > statefulset.yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: web-sts
  namespace: taskflow-sts
  labels:
    app: web-sts
spec:
  serviceName: web-headless
  replicas: 3
  selector:
    matchLabels:
      app: web-sts
  template:
    metadata:
      labels:
        app: web-sts
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 80
          volumeMounts:
            - name: www
              mountPath: /usr/share/nginx/html
          resources:
            requests:
              cpu: "50m"
              memory: "64Mi"
            limits:
              cpu: "100m"
              memory: "128Mi"
  volumeClaimTemplates:
    - metadata:
        name: www
      spec:
        accessModes:
          - ReadWriteOnce
        resources:
          requests:
            storage: 20Mi
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (StatefulSet: identidad estable, headless Service y DNS por réplica):"
echo "1. Crea namespace y Service sin clusterIP: kubectl apply -f ns.yaml -f service-headless.yaml"
echo "2. Levantá el StatefulSet: kubectl apply -f statefulset.yaml"
echo "3. Observá el orden de creación (uno por uno, del 0 al 2):"
echo "   kubectl -n taskflow-sts get pod -w   y después   kubectl -n taskflow-sts get pod"
echo "4. Mirá la jerarquía y los volúmenes: kubectl -n taskflow-sts get sts,pvc,pod"
echo "5. Probá el DNS por réplica desde un Pod cliente:"
echo "   kubectl -n taskflow-sts run dns --rm -it --restart=Never --image=busybox:1.36 --"
echo "   sh -c 'nslookup web-sts-0.web-headless; nslookup web-sts-1.web-headless; nslookup web-sts-2.web-headless'"
echo "6. Mirá la IP de cada réplica y comprobá que es distinta y estable:"
echo "   kubectl -n taskflow-sts get pod -o wide"
echo "7. Borrá la réplica 1 y mirá cómo vuelve con el MISMO nombre y el MISMO PVC:"
echo "   kubectl -n taskflow-sts delete pod web-sts-1"
echo "   kubectl -n taskflow-sts get pod,pvc"
echo "8. Escalá a 5 y después volvé a 3: kubectl -n taskflow-sts scale sts/web-sts --replicas=5"
echo "   kubectl -n taskflow-sts scale sts/web-sts --replicas=3"
echo "   (el orden de borrado es inverso: 4, 3)."
echo "================================================================="
