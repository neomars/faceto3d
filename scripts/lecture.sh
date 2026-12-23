#!/usr/bin/env bash
# L'avatar lit en français le texte que vous tapez. Installe au premier lancement.
# Usage : bash scripts/lecture.sh [ma_photo.jpg | mon_avatar.zip]
# Avec une photo, l'avatar est créé à partir d'elle seule (voir creer_avatar.sh).
# Sans argument : le dernier visage choisi. La page permet aussi d'ajouter une photo et de choisir la voix.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
export MODE=lecture
if [ $# -ge 1 ]; then
  case "${1,,}" in
    *.zip) ;;
    *.jpg|*.jpeg|*.png|*.webp) avatar="$(bash "$DIR/creer_avatar.sh" "$1")"; set -- "$avatar" ;;
    *) echo "ERREUR : donnez une photo (.jpg, .png, .webp) ou un avatar (.zip), pas : $1" >&2; exit 1 ;;
  esac
fi
[ -f "$DIR/../vendor/OpenAvatarChat/.installe_lecture" ] || bash "$DIR/setup_talk.sh"
exec bash "$DIR/run_talk.sh" "$@"
