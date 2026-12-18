#!/usr/bin/env bash
# ============================================================================
# GEN-CLASE — genera el MP4 locucionado de un lab (framework §7)
#   guion .md -> voz IA (edge-tts) -> demo narrado -> cast -> MP4 con audio
#
# Uso:
#   bash scripts/gen-clase.sh 01_fundamentos_git_y_configuracion
#   for lab in 01_… 02_…; do bash scripts/gen-clase.sh "$lab"; done
#
# Requisitos: guion en <mod>/soluciones/<lab>.guion.md, asciinema (setup del
# curso), agg (~/bin/agg) y edge-tts (pip install edge-tts, o EDGE_TTS=...).
#
# Salida: <mod>/locucion/<lab>.mp4 — aborta si la respuesta no queda en verde.
# ============================================================================
set -euo pipefail

LAB="${1:?uso: gen-clase.sh NN_lab_xxx}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/.." && pwd)"
# El módulo no sale del prefijo del lab (los labs se numeran por módulo).
# Se busca en módulos y en unidades de un nivel, por ejemplo 02/unidad-01.
MOD=""
for d in "$REPO"/[0-9][0-9] "$REPO"/[0-9][0-9]/*; do
  [[ -f "$d/scripts/$LAB.sh" ]] && MOD="${d#"$REPO"/}" && break
done
[[ -n "$MOD" ]] || { echo "ERROR: no encuentro $LAB.sh en ningún módulo o unidad" >&2; exit 1; }
VOICE="${VOICE:-es-AR-TomasNeural}"
WORK="/tmp/lab-clase/$LAB"
# El guion puede vivir en <mod>/locucion/ (convención nueva) o
# <mod>/soluciones/ (módulo 01); tiene prioridad el de locucion/
GUION=""
for g in "$REPO/$MOD/locucion/$LAB.guion.md" "$REPO/$MOD/soluciones/$LAB.guion.md"; do
  [[ -f "$g" ]] && GUION="$g" && break
done
OUT="$REPO/$MOD/locucion/$LAB.mp4"
DEMO="$SCRIPT_DIR/demo-clase.sh"
ASCIINEMA="${ASCIINEMA:-$HOME/devops-taskflow-tools/venvs/asciinema/bin/asciinema}"
AGG="${AGG:-$HOME/bin/agg}"

# --- herramientas -------------------------------------------------------
TTS="${EDGE_TTS:-$(command -v edge-tts 2>/dev/null || true)}"
if [[ -z "$TTS" || ! -x "$TTS" ]]; then
  for c in "$HOME/devops-taskflow-tools/venvs/edge-tts/bin/edge-tts" \
           /tmp/tts-demo/bin/edge-tts; do
    [[ -x "$c" ]] && TTS="$c" && break
  done
fi
[[ -n "${TTS:-}" && -x "$TTS" ]] || {
  echo "ERROR: edge-tts no está. Instalalo: pip install edge-tts" >&2
  echo "       (o apuntá con EDGE_TTS=/ruta/a/edge-tts)" >&2; exit 1; }
[[ -x "$ASCIINEMA" ]] || { echo "ERROR: no encuentro asciinema en $ASCIINEMA" >&2; exit 1; }
[[ -x "$AGG" ]] || { echo "ERROR: no encuentro agg en $AGG (ver §7.1 del framework)" >&2; exit 1; }
[[ -f "$GUION" ]] || { echo "ERROR: falta el guion de $LAB (en $MOD/soluciones/ o $MOD/locucion/)" >&2; exit 1; }
[[ -f "$REPO/$MOD/scripts/$LAB.sh" ]] || { echo "ERROR: no existe el lab $LAB" >&2; exit 1; }

mkdir -p "$WORK" "$REPO/$MOD/locucion"
cd "$WORK"
# Limpiar archivos residuales de corridas previas
rm -f seg*.txt voz*.mp3 voz*.srt timing.tsv pass1.out 2>/dev/null

say() { printf '\n\033[1;36m### %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------- 1. voz
say "1/6 Guion -> segmentos de voz ($VOICE)"
python3 - "$GUION" <<'PY'
import re, sys, pathlib
txt = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
heads = re.findall(r'^## (\d+)\. (.*)$', txt, flags=re.M)
parts = re.split(r'^## \d+\. .*$', txt, flags=re.M)[1:]
for (num, _), cuerpo in zip(heads, parts):
    pathlib.Path(f'seg{num}.txt').write_text(' '.join(cuerpo.split()), encoding='utf-8')
print(f"   {len(heads)} secciones")
PY
NSEG=$(ls seg*.txt | wc -l | tr -d ' ')
for i in $(seq 1 "$NSEG"); do
  "$TTS" --voice "$VOICE" --file "seg$i.txt" --write-media "voz$i.mp3" \
         --write-subtitles "voz$i.srt" >/dev/null 2>&1
done
echo "   voz lista: $NSEG segmentos"

# ------------------------------------------------- 2. pase de calibración
say "2/6 Pase de calibración (medir duración de cada paso)"
: > timing.tsv
SLEEPS="$(printf '0 %.0s' $(seq 1 "$NSEG"))" DEMO_LOG="$WORK/timing.tsv" \
  bash "$DEMO" "$LAB" > pass1.out 2>&1 || true
grep -q "TODAS LAS VERIFICACIONES PASARON" pass1.out || {
  echo "ERROR: la respuesta del lab no terminó en verde. Aborto." >&2
  grep -E "FALLA|ERROR" pass1.out | head -5 >&2
  exit 2; }
echo "   verificaciones en verde"

python3 - <<'PY'
import subprocess, pathlib
def dur(f):
    return float(subprocess.check_output(
        ['ffprobe','-v','error','-show_entries','format=duration','-of','csv=p=0',f]).decode())
n = len(list(pathlib.Path('.').glob('seg*.txt')))
A = [dur(f'voz{i}.mp3') for i in range(1, n+1)]
ts = [float(l.split('\t')[0]) for l in pathlib.Path('timing.tsv').read_text().splitlines()]
R = [round(ts[k+1]-ts[k], 3) for k in range(n)]
# Ensure minimum step duration of 1s to avoid audio sync issues
R = [max(1.0, r) for r in R]
sleeps = [round(max(1.0, A[i]-R[i]), 1) for i in range(n)]
pathlib.Path('sleeps.txt').write_text(' '.join(str(s) for s in sleeps))
print("   voz:", [round(a,1) for a in A], "runtime:", R)
print("   sleeps:", sleeps)
PY

# --------------------------------------------------------- 3. grabar cast
say "3/6 Grabando la demo narrada"
export SLEEPS="$(cat sleeps.txt)" DEMO_LOG="$WORK/timing2.tsv"
"$ASCIINEMA" rec --overwrite --quiet \
  --title "TaskFlow - $MOD/$LAB (locucion)" \
  --cols 100 --rows 32 --idle-time-limit 3600 \
  --command "bash '$DEMO' '$LAB'" \
  "$WORK/clase.cast" >/dev/null 2>&1 || true
[[ -s "$WORK/clase.cast" ]] || { echo "ERROR: asciinema no generó el cast" >&2; exit 3; }
grep -q "TODAS LAS VERIFICACIONES PASARON" "$WORK/clase.cast" || {
  echo "ERROR: la grabación no terminó en verde" >&2; exit 3; }
echo "   cast listo"

# ------------------------------------------- 4. audio sincronizado por paso
say "4/6 Audio sincronizado con los pasos grabados"
python3 - <<'PY'
import subprocess, pathlib
def dur(f):
    return float(subprocess.check_output(
        ['ffprobe','-v','error','-show_entries','format=duration','-of','csv=p=0',f]).decode())
n = len(list(pathlib.Path('.').glob('seg*.txt')))
A = [dur(f'voz{i}.mp3') for i in range(1, n+1)]
ts = [float(l.split('\t')[0]) for l in pathlib.Path('timing2.tsv').read_text().splitlines()]
P = [round(ts[k+1]-ts[k], 3) for k in range(n)]
V = round(ts[n]-ts[0], 3)

# Target duration for each segment = max(recorded_step_duration, audio_duration)
# This avoids drift accumulation. Then scale proportionally to match total video duration V.
T_raw = [max(P[i], A[i]) for i in range(n)]
sum_raw = sum(T_raw)
if sum_raw > 0:
    T = [round(t * V / sum_raw, 3) for t in T_raw]
else:
    T = [round(V / n, 3)] * n

# Ensure minimum 0.1s per segment to avoid ffmpeg errors
T = [max(0.1, t) for t in T]

pathlib.Path('targets.txt').write_text('\n'.join(str(t) for t in T))
print("   pasos:", P, "total", V, "| audio final:", round(sum(T), 2))
PY
: > lista.txt
for i in $(seq 1 "$NSEG"); do
  T=$(sed -n "${i}p" targets.txt)
  ffmpeg -v error -y -i "voz$i.mp3" -af apad -t "$T" "seg$i.wav"
  echo "file '$WORK/seg$i.wav'" >> lista.txt
done
ffmpeg -v error -y -f concat -safe 0 -i lista.txt -c copy voz-final.wav

# --------------------------------------------------- 5. cast -> gif -> mp4
say "5/6 Cast -> MP4 (agg + ffmpeg)"
"$AGG" --fps-cap 25 clase.cast clase.gif >/dev/null 2>&1
ffmpeg -v error -y -i clase.gif \
  -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" \
  -c:v libx264 -pix_fmt yuv420p video-raw.mp4
VMP4=$(ffprobe -v error -show_entries format=duration -of csv=p=0 video-raw.mp4)
ADUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 voz-final.wav)
# El cast termina en la última salida: si la voz sigue hablando, se congela
# el último cuadro hasta que termine la narración.
PAD=$(python3 -c "print(round(max(0.0, $ADUR - $VMP4 + 0.2), 3))")
if python3 -c "import sys; sys.exit(0 if $PAD > 0.3 else 1)"; then
  echo "   congelando último cuadro +${PAD}s"
  ffmpeg -v error -y -i video-raw.mp4 \
    -vf "tpad=stop_mode=clone:stop_duration=$PAD,format=yuv420p" \
    -c:v libx264 -movflags +faststart video.mp4
else
  mv video-raw.mp4 video.mp4
fi
VFIN=$(ffprobe -v error -show_entries format=duration -of csv=p=0 video.mp4)
TOT=$(python3 -c "print(round(max($ADUR, $VFIN), 3))")
ffmpeg -v error -y -i voz-final.wav \
  -af "apad,loudnorm=I=-16:TP=-1.5:LRA=11" -t "$TOT" voz-norm.wav

# ------------------------------------------------------------ 6. mux final
say "6/6 Mux final"
ffmpeg -v error -y -i video.mp4 -i voz-norm.wav \
  -map 0:v -map 1:a -c:v copy -c:a aac -b:a 128k -movflags +faststart "$OUT"
SIZE=$(du -h "$OUT" | cut -f1)
echo
echo "LISTO: $OUT  (video ${VFIN}s / audio ${TOT}s, $SIZE)"
