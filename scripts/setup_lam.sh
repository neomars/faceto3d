#!/usr/bin/env bash
# Installe LAM (photo -> tête 3D animable) dans vendor/LAM. En général on passe par lancer.sh, qui vérifie la machine puis appelle ce script.
# Linux ou WSL2, GPU NVIDIA. CUDA Toolkit 12.x ou 11.8 : à défaut, un CUDA 12.1 est installé dans vendor/ (voir lib.sh).
# WITH_EXPORT=1 ajoute l'export de l'avatar animable (Blender + FBX SDK).
set -euo pipefail

. "$(dirname "$0")/lib.sh"
LAM="$VENDOR/LAM"
OSS="https://virutalbuy-public.oss-cn-hangzhou.aliyuncs.com/share/aigc3d/data/LAM"

for cmd in git wget tar make g++ uv; do
  command -v "$cmd" >/dev/null || die "commande manquante : $cmd (lancez plutôt : bash scripts/lancer.sh)"
done
command -v nvidia-smi >/dev/null || die "nvidia-smi introuvable : pilote NVIDIA absent"

ensure_cuda
host_compiler || die "GCC trop récent pour CUDA $CUDA_VER : installez gcc-$(gcc_max_for "$CUDA_VER") et g++-$(gcc_max_for "$CUDA_VER") (lancez plutôt : bash scripts/lancer.sh)"
verify_cuda                                              # peut remplacer le CUDA du système par celui de vendor/ : CU en dépend
TORCH_INDEX="https://download.pytorch.org/whl/$CU"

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
ensure_gradio_compat                                       # Gradio 3.44.3 ne démarre pas avec Starlette ≥ 1.0 (voir lib.sh)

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
  ensure_fbx                                               # ajoute libxml2.so.2 si le système ne l'a plus (voir lib.sh)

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
echo "export=${WITH_EXPORT:-0}" > "$LAM/.setup_ok"       # lancer.sh s'en sert pour ne pas refaire l'installation
echo "Installation terminée. Lancez : bash scripts/lancer.sh"
