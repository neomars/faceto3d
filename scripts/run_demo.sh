#!/usr/bin/env bash
# Lance l'interface web de LAM (photo -> avatar 3D animé).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LAM="$ROOT/vendor/LAM"
BLENDER="$ROOT/vendor/blender-4.0.2-linux-x64/blender"

[ -f "$LAM/.venv/bin/activate" ] || { echo "Lancez d'abord : bash scripts/setup_lam.sh" >&2; exit 1; }
cd "$LAM"
source .venv/bin/activate

if [ -x "$BLENDER" ]; then
  exec python app_lam.py --blender_path "$BLENDER"
fi
exec python app_lam.py
