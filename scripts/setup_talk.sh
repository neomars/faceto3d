#!/usr/bin/env bash
# Installe l'avatar parlant (OpenAvatarChat + LAM) dans vendor/OpenAvatarChat.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OAC="$ROOT/vendor/OpenAvatarChat"
OAC_COMMIT=8b7b3b45bca28ae9ab5fa72ee31bc03c5a99b08b
LLM_MODEL="${LLM_MODEL:-qwen2.5:7b}"
ASR_MODEL="${ASR_MODEL:-openai/whisper-small}"

die() { echo "ERREUR : $*" >&2; exit 1; }

for cmd in git wget tar curl openssl uv ollama; do
  command -v "$cmd" >/dev/null || die "commande manquante : $cmd (voir README)"
done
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

# Module d'écoute en français.
mkdir -p src/handlers/asr/whisper_fr
cp "$ROOT/talk/asr_handler_whisper_fr.py" "$ROOT/talk/pyproject.toml" src/handlers/asr/whisper_fr/

# Le filtre Edge TTS d'origine supprime les accents et les apostrophes.
python_fix='
import pathlib
p = pathlib.Path("src/handlers/tts/edgetts/tts_handler_edgetts.py")
s = p.read_text(encoding="utf-8")
new = "        pattern = r\"[^\\w,.~!?;:\x27’\\- ，。！？]\""
lines = s.split("\n")
hits = [i for i, l in enumerate(lines) if l.lstrip().startswith("pattern = r")]
assert len(hits) == 1, "filtre Edge TTS introuvable"
lines[hits[0]] = new
p.write_text("\n".join(lines), encoding="utf-8")
'
uv run --python 3.11 python -c "$python_fix"

# La configuration est nécessaire à install.py pour choisir les dépendances.
cp "$ROOT/talk/chat_fr.yaml" config/chat_fr.yaml
uv run install.py --config config/chat_fr.yaml
uv run scripts/download_models.py --handler lam --source huggingface
[ -f models/LAM_audio2exp/pretrained_models/lam_audio2exp_streaming.tar ] \
  || die "poids LAM_audio2exp introuvables dans models/LAM_audio2exp/pretrained_models/"
uv run python -c "import sys; from huggingface_hub import snapshot_download; snapshot_download(sys.argv[1])" "$ASR_MODEL"
ollama pull "$LLM_MODEL"

if [ ! -f ssl_certs/localhost.crt ]; then
  openssl req -newkey rsa:2048 -nodes -x509 -days 365 -subj "/CN=localhost" \
    -keyout ssl_certs/localhost.key -out ssl_certs/localhost.crt
fi
echo "Installation terminée. Lancez : bash scripts/run_talk.sh"
