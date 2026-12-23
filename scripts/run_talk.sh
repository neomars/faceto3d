#!/usr/bin/env bash
# Lance l'avatar parlant. MODE=lecture ou MODE=fr (conversation, défaut).
# Usage : bash scripts/run_talk.sh [mon_avatar.zip]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
export NO_PROXY="127.0.0.1,localhost${NO_PROXY:+,$NO_PROXY}"
MODE="${MODE:-fr}"
OAC="$ROOT/vendor/OpenAvatarChat"
LLM_MODEL="${LLM_MODEL:-qwen2.5:7b}"
ASR_MODEL="${ASR_MODEL:-openai/whisper-small}"
VOICE="${VOICE:-fr-FR-DeniseNeural}"
RATE="${RATE:-+0%}"
EXPRESSION="${EXPRESSION:-1.0}"

die() { echo "ERREUR : $*" >&2; exit 1; }

[ -f "$OAC/config/chat_$MODE.yaml" ] || die "lancez d'abord : MODE=$MODE bash scripts/setup_talk.sh"

# Sans argument : avatar d'exemple fourni par OpenAvatarChat.
AVATAR="$OAC/src/handlers/client/ws_lam_client/lam_samples/barbara.zip"
if [ $# -ge 1 ]; then
  [ -f "$1" ] || die "fichier introuvable : $1"
  AVATAR="$(realpath "$1")"
  [[ "$(basename "$AVATAR")" =~ ^[A-Za-z0-9._-]+$ ]] \
    || die "le nom du ZIP ne doit contenir que lettres, chiffres, . _ -"
fi

if [ "$MODE" = fr ]; then
  # Charge le modèle à l'avance : OpenAvatarChat n'attend que 5 s la réponse.
  curl -fsS http://127.0.0.1:11434/api/generate \
  -d "{\"model\":\"$LLM_MODEL\",\"keep_alive\":\"1h\"}" >/dev/null \
  || die "Ollama ne répond pas, ou le modèle $LLM_MODEL est absent"
fi

cd "$OAC"
cp "$ROOT/talk/tts_handler_edge_fr.py" src/handlers/tts/edge_fr/
cp "$ROOT/talk/reader_handler.py" src/handlers/llm/reader/
cp "$ROOT/talk/avatar_handler_expressive.py" "$ROOT/talk/expressions.py" src/handlers/avatar/lam/
# Page web : zone de texte en mode lecture.
python3 "$ROOT/talk/patch_webui.py" src/service/frontend_service/frontend/dist "$MODE"
# LAM laisse l'intérieur de la bouche pâle : on en teinte une copie en rose (couleur de langue).
AVATAR="$(python3 "$ROOT/talk/recolor_mouth.py" "$AVATAR" faceto3d_avatars)"
esc() { printf '%s' "$1" | sed 's/[&|\\]/\\&/g'; }
sed -e "s|__AVATAR__|$(esc "$AVATAR")|" \
    -e "s|__ASR_MODEL__|$(esc "$ASR_MODEL")|" \
    -e "s|__VOICE__|$(esc "$VOICE")|" \
    -e "s|__RATE__|$(esc "$RATE")|" \
    -e "s|__EXPRESSION__|$(esc "$EXPRESSION")|" \
    -e "s|__LLM_MODEL__|$(esc "$LLM_MODEL")|" \
    "$ROOT/talk/chat_$MODE.yaml" > "config/chat_$MODE.yaml"

echo "Ouvrez https://localhost:8282 (acceptez l'avertissement de certificat)."
[ "$MODE" != lecture ] || echo "Écrivez votre texte dans la zone en bas de la page, puis cliquez sur « Faire lire »."
exec uv run src/demo.py --config "config/chat_$MODE.yaml"
