#!/usr/bin/env bash
# Installe LAM (photo -> tête 3D animable) dans vendor/LAM.
# Linux ou WSL2, GPU NVIDIA, CUDA Toolkit 12.x ou 11.8.
# WITH_EXPORT=1 ajoute l'export de l'avatar animable (Blender + FBX SDK).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/vendor"
LAM="$VENDOR/LAM"
OSS="https://virutalbuy-public.oss-cn-hangzhou.aliyuncs.com/share/aigc3d/data/LAM"

die() { echo "ERREUR : $*" >&2; exit 1; }

for cmd in git wget tar make g++ uv; do
  command -v "$cmd" >/dev/null || die "commande manquante : $cmd (voir README)"
done
command -v nvidia-smi >/dev/null || die "nvidia-smi introuvable : pilote NVIDIA absent"
command -v nvcc >/dev/null || die "nvcc introuvable : installez le CUDA Toolkit et ajoutez-le au PATH"

CUDA_VER="$(nvcc --version | sed -n 's/.*release \([0-9]*\.[0-9]*\).*/\1/p')"
case "$CUDA_VER" in
  12.*) CU=cu121 ;;
  11.8) CU=cu118 ;;
  *) die "CUDA Toolkit $CUDA_VER non pris en charge (12.x ou 11.8)" ;;
esac
TORCH_INDEX="https://download.pytorch.org/whl/$CU"

# nvcc refuse un GCC trop récent : on se rabat sur une version plus ancienne.
case "$CUDA_VER" in
  11.8) GCC_MAX=11 ;;
  12.[0-3]) GCC_MAX=12 ;;
  12.[4-7]) GCC_MAX=13 ;;
  *) GCC_MAX=14 ;;
esac
CC="${CC:-gcc}"
if [ "$("$CC" -dumpversion | cut -d. -f1)" -gt "$GCC_MAX" ]; then
  for v in $(seq "$GCC_MAX" -1 9); do
    if command -v "gcc-$v" >/dev/null && command -v "g++-$v" >/dev/null; then
      CC="gcc-$v"; CXX="g++-$v"; break
    fi
  done
  [ "$CC" != gcc ] && [ "$("$CC" -dumpversion | cut -d. -f1)" -le "$GCC_MAX" ] \
    || die "GCC trop récent pour CUDA $CUDA_VER : installez gcc-$GCC_MAX et g++-$GCC_MAX"
fi
export CC CXX="${CXX:-g++}"

mkdir -p "$VENDOR"
[ -d "$LAM/.git" ] || git clone https://github.com/aigc3d/LAM.git "$LAM"
cd "$LAM"

[ -d .venv ] || uv venv --seed --python 3.10 .venv
source .venv/bin/activate

# setuptools < 70 et numpy d'abord : les paquets compilés en ont besoin.
pip install "setuptools<70" wheel numpy==1.23.0 Cython ninja
pip install torch==2.3.0 torchvision==0.18.0 torchaudio==2.3.0 --index-url "$TORCH_INDEX"
pip install xformers==0.0.26.post1 --index-url "$TORCH_INDEX"
# pytorch3d & co importent torch pendant leur compilation : pas d'isolation.
pip install --no-build-isolation -r requirements.txt

( cd external/landmark_detection/FaceBoxesV2/utils && sh make.sh )

if [ ! -f .assets_ok ]; then
  huggingface-cli download 3DAIGC/LAM-assets --local-dir ./tmp
  tar -xf ./tmp/LAM_assets.tar && rm ./tmp/LAM_assets.tar
  tar -xf ./tmp/thirdparty_models.tar && rm -r ./tmp/
  touch .assets_ok
fi

huggingface-cli download 3DAIGC/LAM-20K \
  --local-dir ./model_zoo/lam_models/releases/lam/lam-20k/step_045500/

if [ "${WITH_EXPORT:-0}" = "1" ]; then
  FBX=fbx-2020.3.4-cp310-cp310-manylinux1_x86_64.whl
  [ -f "$VENDOR/$FBX" ] || wget -O "$VENDOR/$FBX" "$OSS/$FBX"
  pip install "$VENDOR/$FBX" pathlib patool

  if [ ! -d "$VENDOR/blender-4.0.2-linux-x64" ]; then
    wget -O "$VENDOR/blender.tar.xz" \
      https://download.blender.org/release/Blender4.0/blender-4.0.2-linux-x64.tar.xz
    tar -xf "$VENDOR/blender.tar.xz" -C "$VENDOR" && rm "$VENDOR/blender.tar.xz"
  fi

  if [ ! -d assets/sample_oac ]; then
    wget -O "$VENDOR/sample_oac.tar" "$OSS/sample_oac.tar"
    tar -xf "$VENDOR/sample_oac.tar" -C assets/ && rm "$VENDOR/sample_oac.tar"
  fi
fi

python -c "import torch; assert torch.cuda.is_available(), 'CUDA indisponible'; print('GPU :', torch.cuda.get_device_name(0))"
echo "Installation terminée. Lancez : bash scripts/run_demo.sh"
