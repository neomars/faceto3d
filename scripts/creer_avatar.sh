#!/usr/bin/env bash
# Crée l'avatar d'une photo, sans vidéo, et écrit sur la sortie standard le chemin de son ZIP.
# Installe LAM au premier usage. La même photo n'est traitée qu'une fois.
# Usage : bash scripts/creer_avatar.sh ma_photo.jpg
set -euo pipefail

. "$(dirname "$0")/lib.sh"
LAM="$VENDOR/LAM"
BLENDER="$VENDOR/blender-4.0.2-linux-x64/blender"

[ $# -eq 1 ] || die "usage : bash scripts/creer_avatar.sh ma_photo.jpg"
[ -f "$1" ] || die "photo introuvable : $1"
PHOTO="$(realpath "$1")"
# Le nom du ZIP reprend celui de la photo (caractères simples) et l'empreinte de son contenu.
stem="$(basename "${PHOTO%.*}")"
name="$(python3 -c 'import sys, unicodedata
text = unicodedata.normalize("NFKD", sys.argv[1].replace("’", " "))
print(text.encode("ascii", "ignore").decode())' "$stem" | LC_ALL=C tr -c 'A-Za-z0-9_\n-' '_')"
ZIP="$VENDOR/avatars/${name:-photo}-$(sha1sum "$PHOTO" | cut -c1-8).zip"

if [ ! -f "$ZIP" ]; then
  (
    if ! grep -qs 'export=1' "$LAM/.setup_ok" || [ ! -x "$BLENDER" ]; then
      WITH_EXPORT=1 bash "$ROOT/scripts/lancer.sh" --installer
    fi
    cd "$LAM"
    source .venv/bin/activate
    # Le CUDA et le compilateur de l'installation : un module peut se compiler au premier usage.
    find_cuda && host_compiler || true
    ensure_fbx                                 # aussi pour une installation faite avant cette vérification
    say "Création de l'avatar à partir de $PHOTO (sans vidéo)…"
    python "$ROOT/talk/make_avatar.py" "$PHOTO" "$ZIP" "$BLENDER"
  ) >&2                                   # la sortie standard ne porte que le chemin du ZIP
fi
printf '%s\n' "$ZIP"
