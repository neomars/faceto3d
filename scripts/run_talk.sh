#!/usr/bin/env bash
# Lance l'avatar parlant. MODE=lecture ou MODE=fr (conversation, défaut).
# Usage : bash scripts/run_talk.sh [mon_avatar.zip]
# En mode lecture, le visage et la voix choisis (dans la page ou au lancement) sont repris la fois suivante.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
export NO_PROXY="127.0.0.1,localhost${NO_PROXY:+,$NO_PROXY}"
MODE="${MODE:-fr}"
OAC="$ROOT/vendor/OpenAvatarChat"
LLM_MODEL="${LLM_MODEL:-qwen2.5:7b}"
ASR_MODEL="${ASR_MODEL:-openai/whisper-small}"
ETAT="$ROOT/vendor/avatars"                                     # visages créés, visage et voix choisis
VOICE_DONNEE="${VOICE:-}"
VOICE="${VOICE:-fr-FR-DeniseNeural}"
RATE="${RATE:-+0%}"
EXPRESSION="${EXPRESSION:-1.0}"

die() { echo "ERREUR : $*" >&2; exit 1; }

[ -f "$OAC/config/chat_$MODE.yaml" ] || die "lancez d'abord : MODE=$MODE bash scripts/setup_talk.sh"

# Sans argument : en mode lecture, le dernier visage choisi ; sinon l'avatar d'exemple d'OpenAvatarChat.
AVATAR="$OAC/src/handlers/client/ws_lam_client/lam_samples/barbara.zip"
if [ $# -ge 1 ]; then
  [ -f "$1" ] || die "fichier introuvable : $1"
  AVATAR="$(realpath "$1")"
  [[ "$(basename "$AVATAR")" =~ ^[A-Za-z0-9._-]+$ ]] \
    || die "le nom du ZIP ne doit contenir que lettres, chiffres, . _ -"
elif [ "$MODE" = lecture ] && [ -f "$ETAT/courant.txt" ] && [ -f "$(cat "$ETAT/courant.txt")" ]; then
  AVATAR="$(cat "$ETAT/courant.txt")"
fi
SOURCE="$AVATAR"
if [ "$MODE" = lecture ]; then
  mkdir -p "$ETAT"
  printf '%s\n' "$SOURCE" > "$ETAT/courant.txt"
  # VOICE=… l'emporte sur la voix gardée, et la remplace.
  [ -z "$VOICE_DONNEE" ] || printf '%s\n' "$VOICE_DONNEE" > "$ETAT/voix.txt"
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
mkdir -p src/handlers/client/faceto3d
cp "$ROOT/talk/studio_client_handler.py" src/handlers/client/faceto3d/
# Page web : zone de texte en mode lecture.
python3 "$ROOT/talk/patch_webui.py" src/service/frontend_service/frontend/dist "$MODE"
# LAM laisse l'intérieur de la bouche pâle : on en teinte une copie en rose (couleur de langue).
AVATAR="$(python3 "$ROOT/talk/recolor_mouth.py" "$AVATAR" faceto3d_avatars)"
esc() { printf '%s' "$1" | sed 's/[&|\\]/\\&/g'; }
sed -e "s|__AVATAR__|$(esc "$AVATAR")|" \
    -e "s|__SOURCE__|$(esc "$SOURCE")|" \
    -e "s|__ROOT__|$(esc "$ROOT")|g" \
    -e "s|__ASR_MODEL__|$(esc "$ASR_MODEL")|" \
    -e "s|__VOICE__|$(esc "$VOICE")|" \
    -e "s|__RATE__|$(esc "$RATE")|" \
    -e "s|__EXPRESSION__|$(esc "$EXPRESSION")|" \
    -e "s|__LLM_MODEL__|$(esc "$LLM_MODEL")|" \
    "$ROOT/talk/chat_$MODE.yaml" > "config/chat_$MODE.yaml"

echo "Ouvrez https://localhost:8282 (acceptez l'avertissement de certificat)."
[ "$MODE" != lecture ] || echo "En bas de la page : votre texte, « Faire lire », et le choix du visage (photo) et de la voix."
exec uv run src/demo.py --config "config/chat_$MODE.yaml"
