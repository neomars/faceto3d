#!/usr/bin/env bash
# Installe l'avatar parlant (OpenAvatarChat + LAM) dans vendor/OpenAvatarChat.
# MODE=lecture : l'avatar lit un texte saisi (ni Ollama ni reconnaissance vocale).
# MODE=fr (défaut) : conversation en français.
set -euo pipefail

. "$(dirname "$0")/lib.sh"
export PATH="$HOME/.local/bin:$PATH"
OAC="$ROOT/vendor/OpenAvatarChat"
OAC_COMMIT=8b7b3b45bca28ae9ab5fa72ee31bc03c5a99b08b
MODE="${MODE:-fr}"
LLM_MODEL="${LLM_MODEL:-qwen2.5:7b}"
ASR_MODEL="${ASR_MODEL:-openai/whisper-small}"

if have_dpkg; then
  missing="$(pkg_missing git git-lfs wget curl openssl libopus0)"
  [ -z "$missing" ] || apt_install $missing
fi
command -v uv >/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh
for cmd in git wget tar curl openssl uv; do
  command -v "$cmd" >/dev/null || die "commande manquante : $cmd"
done
[ "$MODE" != fr ] || command -v ollama >/dev/null || die "commande manquante : ollama (voir README)"
git lfs version >/dev/null 2>&1 || die "git-lfs manquant (voir README)"
command -v nvidia-smi >/dev/null || die "nvidia-smi introuvable : pilote NVIDIA absent"

mkdir -p "$ROOT/vendor"
if [ ! -d "$OAC/.git" ]; then
  git clone https://github.com/HumanAIGC-Engineering/OpenAvatarChat.git "$OAC"
  git -C "$OAC" checkout -q "$OAC_COMMIT"
fi
cd "$OAC"
git submodule update --init \
  src/handlers/vad/silerovad/silero_vad \
  src/handlers/avatar/lam/LAM_Audio2Expression \
  src/service/frontend_service/frontend

# Nos modules : écoute, voix et lecture en français.
mkdir -p src/handlers/asr/whisper_fr src/handlers/tts/edge_fr src/handlers/llm/reader
cp "$ROOT/talk/asr_handler_whisper_fr.py" src/handlers/asr/whisper_fr/
cp "$ROOT/talk/pyproject_asr.toml" src/handlers/asr/whisper_fr/pyproject.toml
cp "$ROOT/talk/tts_handler_edge_fr.py" src/handlers/tts/edge_fr/
cp "$ROOT/talk/pyproject_tts.toml" src/handlers/tts/edge_fr/pyproject.toml
cp "$ROOT/talk/reader_handler.py" src/handlers/llm/reader/
cp "$ROOT/talk/avatar_handler_expressive.py" "$ROOT/talk/expressions.py" src/handlers/avatar/lam/

# La configuration est nécessaire à install.py pour choisir les dépendances.
cp "$ROOT/talk/chat_$MODE.yaml" "config/chat_$MODE.yaml"
uv run --python 3.11 install.py --config "config/chat_$MODE.yaml"
uv run scripts/download_models.py --handler lam --source huggingface
[ -f models/LAM_audio2exp/pretrained_models/lam_audio2exp_streaming.tar ] \
  || die "poids LAM_audio2exp introuvables dans models/LAM_audio2exp/pretrained_models/"
if [ "$MODE" = fr ]; then
  uv run python -c "import sys; from huggingface_hub import snapshot_download; snapshot_download(sys.argv[1])" "$ASR_MODEL"
  ollama pull "$LLM_MODEL"
fi
if [ ! -f ssl_certs/localhost.crt ]; then
  openssl req -newkey rsa:2048 -nodes -x509 -days 365 -subj "/CN=localhost" \
    -keyout ssl_certs/localhost.key -out ssl_certs/localhost.crt
fi
touch ".installe_$MODE"
echo "Installation terminée."
