#!/usr/bin/env bash
# Démonstration d'origine de LAM : un avatar animé par des vidéos d'exemple, sans texte à lire.
# Elle ne sert pas à faire lire un texte : pour cela, bash scripts/lancer.sh ma_photo.jpg
set -euo pipefail

. "$(dirname "$0")/lib.sh"
LAM="$VENDOR/LAM"
BLENDER="$ROOT/vendor/blender-4.0.2-linux-x64/blender"

[ -f "$LAM/.venv/bin/activate" ] || { echo "Lancez d'abord : bash scripts/lancer.sh" >&2; exit 1; }
cd "$LAM"
source .venv/bin/activate

# Corrige aussi une installation faite avant ce correctif, sans rien recompiler (Gradio 3.44.3 et Starlette ≥ 1.0 : voir lib.sh).
ensure_gradio_compat
# Gradio vérifie que http://127.0.0.1:7860 répond : un proxy défini dans l'environnement ne doit pas s'en mêler.
export NO_PROXY="127.0.0.1,localhost${NO_PROXY:+,$NO_PROXY}" no_proxy="127.0.0.1,localhost${no_proxy:+,$no_proxy}"

# Le CUDA et le compilateur utilisés à l'installation (utiles si un module se compile à l'exécution) ; sans effet s'il n'y en a pas.
find_cuda && host_compiler || true

# Sans mouvement sélectionné, « Generate » plante : on présélectionne le premier.
MOTIONS=(assets/sample_motion/export/*/*.mp4)
[ -f "${MOTIONS[0]}" ] || { echo "Mouvements d'exemple absents de vendor/LAM/assets/sample_motion : supprimez vendor/LAM/.assets_ok puis lancez bash scripts/lancer.sh --reinstaller" >&2; exit 1; }
if ! grep -q "value=sorted(glob" app_lam.py; then
  sed -i "s|video_input = gr.Video(label='Input Video',|& value=sorted(glob('./assets/sample_motion/export/*/*.mp4'))[0],|" app_lam.py
fi

if [ -x "$BLENDER" ]; then
  exec python app_lam.py --blender_path "$BLENDER"
fi
exec python app_lam.py
