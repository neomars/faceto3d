#!/usr/bin/env bash
# Lance l'interface web de LAM (photo -> avatar 3D animé).
set -euo pipefail

. "$(dirname "$0")/lib.sh"
LAM="$VENDOR/LAM"
BLENDER="$ROOT/vendor/blender-4.0.2-linux-x64/blender"

[ -f "$LAM/.venv/bin/activate" ] || { echo "Lancez d'abord : bash scripts/lancer.sh" >&2; exit 1; }
cd "$LAM"
source .venv/bin/activate

# Le CUDA et le compilateur utilisés à l'installation (utiles si un module se compile à l'exécution) ; sans effet s'il n'y en a pas.
find_cuda && host_compiler || true

if [ -x "$BLENDER" ]; then
  exec python app_lam.py --blender_path "$BLENDER"
fi
exec python app_lam.py
