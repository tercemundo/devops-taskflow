#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="/tmp/lab-docker-logs"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app"
cd "$WORK_DIR"

cat << 'EOF' > app/noisy.sh
#!/bin/sh
i=1
while [ "$i" -le 5000 ]; do
  echo "{\"ts\":\"2026-01-01T00:00:00Z\",\"n\":$i,\"level\":\"INFO\",\"msg\":\"generado por tf-lab\"}"
  i=$((i + 1))
  sleep 0.01
done
EOF
chmod +x app/noisy.sh

echo ""
echo "================================================================="
echo "ESCENARIO LISTO EN: $WORK_DIR"
echo "CONSIGNA (logs con rotacion, docker stats y limpieza SELECTIVA):"
echo "1. Arranca un contenedor ruidoso con ROTACION de logs (sólo aplica al crearlo):"
echo "   docker run -d --name tf-lab-noisy \\"
echo "     --log-opt max-size=2m --log-opt max-file=3 \\"
echo "     alpine:3.20 sh /dev/stdin <<<'i=1; while [ \$i -le 20000 ]; do echo \"linea \$i de log\"; i=\$((i+1)); done; sleep 3600'"
echo "   # Con esos opts, como mucho ocuparás ~6MB (2MB x 3 archivos) en disco"
echo "2. Verificá que la rotación quedó aplicada al contenedor:"
echo "   docker inspect --format '{{json .HostConfig.LogConfig}}' tf-lab-noisy"
echo "   # {\"Type\":\"json-file\",\"Config\":{\"max-size\":\"2m\",\"max-file\":\"3\"}}"
echo "3. Localizá los archivos de log en el host (json-file):"
echo "   LOG=\$(docker inspect --format '{{.LogPath}}' tf-lab-noisy)"
echo "   echo \$LOG && ls -lh \$(dirname \$LOG) | head"
echo "   tail -c 300 \$LOG"
echo "4. Leé logs con filtros (sin entrar al contenedor):"
echo "   docker logs --tail 5 --timestamps tf-lab-noisy"
echo "   docker logs --since 10m --until 1m tf-lab-noisy"
echo "   docker logs -f --tail 0 tf-lab-noisy      # seguir en vivo (Ctrl+C)"
echo "   docker logs --until 1s tf-lab-noisy | wc -l"
echo "5. Métricas de runtime (no confundir con la app):"
echo "   docker stats --no-stream"
echo "   docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}'"
echo "   docker stats tf-lab-noisy --no-stream --format '{{.MemPerc}}'"
echo "6. Inventario y consumo del daemon:"
echo "   docker system df"
echo "   docker system df -v | sed -n '1,40p'"
echo "   docker images -f dangling=true"
echo "7. LIMPIEZA SELECTIVA (¡ojo en un host con producción!):"
echo "   # NUNCA corras a la ligera en este equipo:"
echo "   #   docker system prune -a --volumes     <- borraria imágenes y datos de otros proyectos"
echo "   #   docker image prune -a                 <- borra TODA imagen no referenciada"
echo "   # Lo correcto: acotar por nombre/etiqueta:"
echo "   docker ps -a --filter name=tf-lab- --format '{{.Names}}\t{{.Status}}'"
echo "   docker images --filter=reference='tf-lab-*' --format '{{.Repository}}:{{.Tag}}'"
echo "   docker stop tf-lab-noisy && docker rm tf-lab-noisy"
echo "   # y para el final: bash 02/cleanup/09_lab_logs_rotacion_y_stats.cleanup.sh"
echo "8. Si querés rotación GLOBAL de logs (aplica a contenedores nuevos), agregá en"
echo "   /etc/docker/daemon.json y reiniciá el daemon:"
echo '   {"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}'
echo "================================================================="
