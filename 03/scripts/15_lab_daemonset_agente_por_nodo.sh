#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-daemonset"
EXPECTED_WORK_DIR="/tmp/lab-k8s-daemonset"
NS="taskflow-daemonset"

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
  name: taskflow-daemonset
  labels:
    curso: devops-taskflow
EOF

cat << 'EOF' > daemonset.yaml
apiVersion: apps/v1
kind: DaemonSet
metadata:
  name: log-agent
  namespace: taskflow-daemonset
  labels:
    app: log-agent
spec:
  selector:
    matchLabels:
      app: log-agent
  template:
    metadata:
      labels:
        app: log-agent
    spec:
      tolerations:
        - key: node-role.kubernetes.io/control-plane
          operator: Exists
          effect: NoSchedule
      containers:
        - name: agent
          image: busybox:1.36
          imagePullPolicy: IfNotPresent
          env:
            - name: NODE_NAME
              valueFrom:
                fieldRef:
                  fieldPath: spec.nodeName
            - name: POD_IP
              valueFrom:
                fieldRef:
                  fieldPath: status.hostIP
          command:
            - sh
            - -c
            - 'while true; do echo "$(date -Is) agente=$NODE_NAME hostIP=$POD_IP heartbeat" >> /var/log/taskflow-agent/heartbeat.log; sleep 30; done'
          volumeMounts:
            - name: host-logs
              mountPath: /var/log/taskflow-agent
          resources:
            requests:
              cpu: "10m"
              memory: "8Mi"
            limits:
              cpu: "50m"
              memory: "16Mi"
      volumes:
        - name: host-logs
          hostPath:
            path: /var/log/taskflow-agent
            type: DirectoryOrCreate
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (DaemonSet: un agente por nodo con hostPath, downward API y tolerations):"
echo "1. Listá los nodos del clúster: kubectl get nodes"
echo "2. Crea namespace y DaemonSet: kubectl apply -f ns.yaml -f daemonset.yaml"
echo "3. Verificá que hay UN Pod por nodo (y que coincide con la cantidad de nodos):"
echo "   kubectl -n taskflow-daemonset get ds"
echo "   kubectl -n taskflow-daemonset get pod -o wide"
echo "4. Mirá el downward API en acción: la IP del host y el nombre del nodo están en el env:"
echo "   kubectl -n taskflow-daemonset get pod -o jsonpath='{range .items[*]}{.metadata.name}{\" node=\"}{.spec.nodeName}{\"\\n\"}{end}'"
echo "5. Mirá el archivo hostPath creado en el nodo (desde dentro del Pod):"
echo "   kubectl -n taskflow-daemonset exec <pod> -- tail -3 /var/log/taskflow-agent/heartbeat.log"
echo "6. Y comprobá que es el MISMO archivo en el host del nodo:"
echo "   docker exec <nodo> tail -3 /var/log/taskflow-agent/heartbeat.log"
echo "7. Etiquetá un nodo y comprobá que el DaemonSet lo sigue cubriendo (no depende de"
echo "   nodeSelector, cubre todos los nodos): kubectl label node <nodo> area=lab --overwrite"
echo "8. Agregá un nodo nuevo al clúster (o imaginá hacerlo) y observá que el DaemonSet"
echo "   crea el Pod automáticamente en él. Por último, borrá el DaemonSet:"
echo "   kubectl -n taskflow-daemonset delete ds log-agent"
echo "   (los Pods se eliminan con él, y el archivo en el nodo queda como evidencia)."
echo "================================================================="
