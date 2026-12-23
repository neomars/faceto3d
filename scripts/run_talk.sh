#!/usr/bin/env bash
# Lance la conversation avec l'avatar.
# Usage : bash scripts/run_talk.sh [mon_avatar.zip]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OAC="$ROOT/vendor/OpenAvatarChat"
LLM_MODEL="${LLM_MODEL:-qwen2.5:7b}"
ASR_MODEL="${ASR_MODEL:-openai/whisper-small}"
VOICE="${VOICE:-fr-FR-DeniseNeural}"

die() { echo "ERREUR : $*" >&2; exit 1; }

[ -f "$OAC/config/chat_fr.yaml" ] || die "lancez d'abord : bash scripts/setup_talk.sh"

# Sans argument : avatar d'exemple fourni par OpenAvatarChat.
AVATAR="lam_samples/barbara.zip"
if [ $# -ge 1 ]; then
  [ -f "$1" ] || die "fichier introuvable : $1"
  AVATAR="$(realpath "$1")"
  [[ "$(basename "$AVATAR")" =~ ^[A-Za-z0-9._-]+$ ]] \
    || die "le nom du ZIP ne doit contenir que lettres, chiffres, . _ -"
fi

# Charge le modèle à l'avance : OpenAvatarChat n'attend que 5 s la réponse.
curl -fsS http://127.0.0.1:11434/api/generate \
  -d "{\"model\":\"$LLM_MODEL\",\"keep_alive\":\"1h\"}" >/dev/null \
  || die "Ollama ne répond pas, ou le modèle $LLM_MODEL est absent"

cd "$OAC"
esc() { printf '%s' "$1" | sed 's/[&|\\]/\\&/g'; }
sed -e "s|__AVATAR__|$(esc "$AVATAR")|" \
    -e "s|__ASR_MODEL__|$(esc "$ASR_MODEL")|" \
    -e "s|__VOICE__|$(esc "$VOICE")|" \
    -e "s|__LLM_MODEL__|$(esc "$LLM_MODEL")|" \
    "$ROOT/talk/chat_fr.yaml" > config/chat_fr.yaml

echo "Ouvrez https://localhost:8282 (acceptez l'avertissement de certificat)."
exec uv run src/demo.py --config config/chat_fr.yaml
