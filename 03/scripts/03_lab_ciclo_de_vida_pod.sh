#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-k8s-lifecycle"
EXPECTED_WORK_DIR="/tmp/lab-k8s-lifecycle"
NS="taskflow-lifecycle"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

cat << 'EOF' > ns-pods.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskflow-lifecycle
  labels:
    curso: devops-taskflow
EOF

cat << 'EOF' > pod-exito.yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-exito
  namespace: taskflow-lifecycle
  labels:
    caso: exito
spec:
  restartPolicy: Never
  containers:
    - name: tarea
      image: busybox:1.36
      imagePullPolicy: IfNotPresent
      command:
        - sh
        - -c
        - 'echo "arranque OK"; sleep 2; echo "termine sin errores"'
      resources:
        requests:
          cpu: "20m"
          memory: "16Mi"
        limits:
          cpu: "100m"
          memory: "64Mi"
EOF

cat << 'EOF' > pod-fallo.yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-fallo
  namespace: taskflow-lifecycle
  labels:
    caso: fallo
spec:
  restartPolicy: Never
  containers:
    - name: tarea
      image: busybox:1.36
      imagePullPolicy: IfNotPresent
      command:
        - sh
        - -c
        - 'echo "error simulado" >&2; exit 1'
      resources:
        requests:
          cpu: "20m"
          memory: "16Mi"
        limits:
          cpu: "100m"
          memory: "64Mi"
EOF

cat << 'EOF' > pod-crasheo.yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-crasheo
  namespace: taskflow-lifecycle
  labels:
    caso: crasheo
spec:
  restartPolicy: Always
  containers:
    - name: fragil
      image: busybox:1.36
      imagePullPolicy: IfNotPresent
      command:
        - sh
        - -c
        - 'echo "arranque fragil"; exit 1'
      resources:
        requests:
          cpu: "20m"
          memory: "16Mi"
        limits:
          cpu: "100m"
          memory: "64Mi"
EOF

echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (Fases del Pod, restartPolicy, CrashLoopBackOff y logs previos):"
echo "1. Crea el namespace: kubectl apply -f ns-pods.yaml"
echo "2. Lanzá los tres Pods y mirá sus fases:"
echo "   kubectl apply -f pod-exito.yaml -f pod-fallo.yaml -f pod-crasheo.yaml"
echo "   kubectl -n taskflow-lifecycle get pod -w"
echo "3. Explicá la fase de cada uno: pod-exito -> Succeeded, pod-fallo -> Failed,"
echo "   pod-crasheo -> CrashLoopBackOff (con restartPolicy: Always)."
echo "4. Mirá los logs de cada caso:"
echo "   kubectl -n taskflow-lifecycle logs pod-exito"
echo "   kubectl -n taskflow-lifecycle logs pod-fallo"
echo "   kubectl -n taskflow-lifecycle logs pod-crasheo"
echo "5. Contá los reinicios y mirá el último estado:"
echo "   kubectl -n taskflow-lifecycle get pod pod-crasheo"
echo "   kubectl -n taskflow-lifecycle describe pod pod-crasheo | grep -A6 'Last State'"
echo "6. Recuperá la salida del intento anterior: kubectl -n taskflow-lifecycle logs pod-crasheo --previous"
echo "7. restartPolicy es inmutable en un Pod existente: copiá pod-fallo.yaml a"
echo "   pod-fallo-always.yaml, cambiá restartPolicy a Always, borrá pod-fallo y aplicá el nuevo"
echo "   para ver cómo el mismo error deja de ser Failed y pasa a reiniciarse."
echo "================================================================="
