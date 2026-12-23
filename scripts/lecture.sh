#!/usr/bin/env bash
# L'avatar lit en français le texte que vous tapez. Installe au premier lancement.
# Usage : bash scripts/lecture.sh [mon_avatar.zip]
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
export MODE=lecture
[ -f "$DIR/../vendor/OpenAvatarChat/.installe_lecture" ] || bash "$DIR/setup_talk.sh"
exec bash "$DIR/run_talk.sh" "$@"
