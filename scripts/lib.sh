#!/usr/bin/env bash
# Fonctions communes à lancer.sh, setup_lam.sh et run_demo.sh (à « sourcer » : . scripts/lib.sh). Rien ne s'exécute ici.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR="$ROOT/vendor"
VENDOR_CUDA="$VENDOR/cuda-12.1"         # CUDA Toolkit 12.1 installé ici si la machine n'en a pas de compatible (voir install_cuda_local)
CHECK_ONLY="${CHECK_ONLY:-0}"           # 1 : on vérifie et on rapporte, sans rien installer
PENDING=()                              # ce que lancer.sh installera (mode --verifier)
BLOCKED=()                              # ce que seul l'utilisateur peut régler (pilote, GPU…)

say()  { printf '%s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }
todo() { printf '  ✗ %s\n' "$*"; PENDING+=("$*"); }
die()  { printf '\nERREUR : %s\n' "$*" >&2; exit 1; }
# problème que nous ne pouvons pas régler à la place de l'utilisateur : fatal, sauf en mode --verifier où l'on continue la liste
block() {
  if [ "$CHECK_ONLY" = 1 ]; then printf '  ✗ %s\n' "$*"; BLOCKED+=("$*"); else die "$*"; fi
}

# ---- paquets système (Debian / Ubuntu) -------------------------------------------------------------------------------------------

have_dpkg() { command -v dpkg >/dev/null && command -v apt-get >/dev/null; }
pkg_missing() {  # pkg_missing paquet… : affiche ceux qui ne sont pas installés
  local p
  for p in "$@"; do dpkg -s "$p" >/dev/null 2>&1 || printf '%s\n' "$p"; done
}
apt_install() {  # apt_install paquet… : installe avec sudo si on n'est pas root (le mot de passe peut être demandé)
  have_dpkg || die "installation automatique impossible ici (pas de apt) : installez à la main : $*"
  local s=""
  if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null || die "sudo est introuvable : installez à la main (en root) : apt-get install $*"
    s=sudo
  fi
  say "  → $s apt-get install -y $*"
  $s apt-get install -y "$@" || { $s apt-get update && $s apt-get install -y "$@"; } \
    || die "apt n'a pas pu installer : $*"
}

# ---- CUDA Toolkit ------------------------------------------------------------------------------------------------------------------
# On n'a besoin que du compilateur et des en-têtes (nvcc) : PyTorch apporte ses propres bibliothèques CUDA. LAM veut un CUDA 12.x ou 11.8 ;
# un CUDA plus récent (13.x) installé sur la machine est laissé tel quel : on utilise alors un CUDA 12.1 placé dans vendor/.

nvcc_ver() { "$1" --version 2>/dev/null | sed -n 's/.*release \([0-9]*\.[0-9]*\).*/\1/p' | head -1; }
cuda_ok()  { case "${1:-}" in 12.*|11.8) return 0 ;; *) return 1 ;; esac; }

# use_cuda <dossier> : adopte ce CUDA (CUDA_HOME, PATH, CUDA_VER, CU) s'il a un nvcc de version prise en charge ; sinon rend 1
use_cuda() {
  local d="$1" v
  [ -x "$d/bin/nvcc" ] || return 1
  v="$(nvcc_ver "$d/bin/nvcc")"
  cuda_ok "$v" || return 1
  if [ "$d" = "$VENDOR_CUDA" ] && [ "$CHECK_ONLY" != 1 ]; then patch_cuda_headers "$d"; fi
  CUDA_HOME="$d"; CUDA_VER="$v"
  case "$v" in 11.8) CU=cu118 ;; *) CU=cu121 ;; esac     # roues PyTorch : cu121 pour tout CUDA 12.x
  export CUDA_HOME CUDA_VER CU
  case ":$PATH:" in *":$d/bin:"*) ;; *) export PATH="$d/bin:$PATH" ;; esac
  return 0
}

# find_cuda : cherche un CUDA utilisable, dans cet ordre : CUDA_HOME, nvcc du PATH, vendor/cuda-12.1, /usr/local/cuda-12.* ; rend 1 sinon
find_cuda() {
  local d
  if [ -n "${CUDA_HOME:-}" ]; then
    use_cuda "$CUDA_HOME" && return 0
    warn "CUDA_HOME=$CUDA_HOME ne contient pas de nvcc 12.x ou 11.8 utilisable : ignoré"
  fi
  if command -v nvcc >/dev/null; then
    d="$(dirname "$(dirname "$(readlink -f "$(command -v nvcc)")")")"
    use_cuda "$d" && return 0
  fi
  if [ -f "$VENDOR_CUDA/.ok" ]; then use_cuda "$VENDOR_CUDA" && return 0; fi
  for d in $(ls -d /usr/local/cuda-12.* /usr/local/cuda-11.8 2>/dev/null | sort -rV); do
    use_cuda "$d" && return 0
  done
  return 1
}

# ensure_micromamba : télécharge dans vendor/ micromamba, qui installe des paquets conda sans root
ensure_micromamba() {
  command -v wget >/dev/null || die "wget est nécessaire (sudo apt install wget)"
  local mm="$VENDOR/micromamba"
  mkdir -p "$VENDOR"
  export MAMBA_ROOT_PREFIX="$VENDOR/mamba"
  [ ! -x "$mm" ] || return 0
  say "  → téléchargement de micromamba (≈ 19 Mo)"
  wget -q --show-progress -O "$mm.part" https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-linux-64 \
    || { rm -f "$mm.part"; die "téléchargement de micromamba impossible (réseau ? github.com bloqué ?)"; }
  chmod +x "$mm.part" && mv "$mm.part" "$mm"
}

# install_cuda_local : CUDA Toolkit 12.1 dans vendor/cuda-12.1, sans root ni installateur NVIDIA (micromamba + canal conda de NVIDIA).
# Le CUDA du système n'est pas touché. ≈ 1 Go à télécharger, ≈ 1,8 Go sur le disque.
install_cuda_local() {
  [ "$(uname -m)" = x86_64 ] || die "l'installation automatique de CUDA ne prend en charge que x86_64 (ici : $(uname -m)). Installez un CUDA Toolkit 12.x et mettez nvcc dans le PATH."
  ensure_micromamba
  rm -rf "$VENDOR_CUDA"                                   # reste d'une installation interrompue
  say "  → installation de CUDA Toolkit 12.1 dans $VENDOR_CUDA (≈ 1 Go, quelques minutes)"
  "$VENDOR/micromamba" create -y --no-rc -p "$VENDOR_CUDA" -c nvidia/label/cuda-12.1.0 -c conda-forge \
      cuda-nvcc=12.1 cuda-cudart-dev=12.1 cuda-cudart-static=12.1 cuda-cccl=12.1 cuda-profiler-api=12.1 cuda-nvrtc-dev=12.1 \
      libcublas-dev libcusparse-dev libcusolver-dev libcurand-dev libcufft-dev \
    || { rm -rf "$VENDOR_CUDA"; die "l'installation de CUDA 12.1 a échoué (réseau ? espace disque ?)"; }
  ln -sfn lib "$VENDOR_CUDA/lib64"                        # PyTorch cherche les bibliothèques CUDA dans lib64
  patch_cuda_headers "$VENDOR_CUDA"
  cuda_ok "$(nvcc_ver "$VENDOR_CUDA/bin/nvcc")" || { rm -rf "$VENDOR_CUDA"; die "nvcc ne fonctionne pas après l'installation de CUDA 12.1"; }
  touch "$VENDOR_CUDA/.ok"
}

# patch_cuda_headers <dossier> : les en-têtes de CUDA ≤ 12.x déclarent cospi, sinpi et rsqrt (et leurs variantes float) sans « noexcept », alors que la
# glibc ≥ 2.41 (Ubuntu 25.04 et plus récentes, Fedora 42…) les déclare avec : nvcc refuse alors tout fichier .cu (« exception specification is incompatible
# with that of previous function "cospi" »). On ajoute « noexcept (true) » (comme la glibc ; la macro __THROW n'existe pas encore à la deuxième passe de compilation) à ces six
# fonctions partout où CUDA les déclare ou les définit (crt/math_functions.h et .hpp). Idempotent ; ne s'applique qu'à notre copie de CUDA dans vendor/, jamais à celle du système.
patch_cuda_headers() {
  local dir="$1" f todo=0
  local re_decl='(rsqrt|sinpi|cospi)f?\((double|float) x\);'                                       # déclarations « extern » de math_functions.h
  local re_fwd='^__func__\((double|float) (rsqrt|sinpi|cospi)f?\((const )?(double|float) a\)\);?[[:space:]]*$'   # redéclarations et définitions
  for f in math_functions.h math_functions.hpp; do
    [ -f "$dir/include/crt/$f" ] || continue
    grep -qE "$re_decl|$re_fwd" "$dir/include/crt/$f" && todo=1
  done
  [ "$todo" = 1 ] || return 0                                                                      # déjà corrigé, ou en-têtes différents
  [ -w "$dir/include/crt/math_functions.h" ] || return 0
  for f in math_functions.h math_functions.hpp; do
    [ -f "$dir/include/crt/$f" ] || continue
    sed -i -E -e "s/((rsqrt|sinpi|cospi)f?\((double|float) x\));/\1 noexcept (true);/" \
              -e "s/^(__func__\((double|float) (rsqrt|sinpi|cospi)f?\((const )?(double|float) a\)\))(;?)[[:space:]]*\$/\1 noexcept (true)\6/" \
      "$dir/include/crt/$f"
  done
}

# cuda_compile_test : compile et lie un minuscule programme CUDA avec le CUDA et le compilateur choisis, en incluant <cmath> comme le fera PyTorch.
# Rend 0 si ça marche ; sinon rend 1 et met la fin des messages d'erreur de nvcc dans CUDA_TEST_LOG.
cuda_compile_test() {
  local d; d="$(mktemp -d)"
  cat > "$d/t.cu" <<'EOF2'
#include <cmath>
#include <cuda_runtime.h>
#include <cuda_fp16.h>
__global__ void k(float *x) { x[0] = rsqrtf(x[0]) + sinpif(x[0]) + cospif(x[0]) + std::sqrt(x[1]); }
int main() { return 0; }
EOF2
  if "$CUDA_HOME/bin/nvcc" -std=c++17 -c "$d/t.cu" -o "$d/t.o" > "$d/log" 2>&1 && "$CUDA_HOME/bin/nvcc" "$d/t.o" -o "$d/t" >> "$d/log" 2>&1; then
    rm -rf "$d"; return 0
  fi
  CUDA_TEST_LOG="$(grep -E 'error|Error|cannot find' "$d/log" | head -4)"
  rm -rf "$d"; return 1
}

# ensure_cuda : choisit un CUDA (installe celui de vendor/ s'il le faut) ; en mode --verifier, dit seulement ce qui serait fait
ensure_cuda() {
  local other=""
  CUDA_READY=0                                                  # 1 : un CUDA est installé et adopté (CUDA_HOME, PATH)
  if find_cuda; then ok "CUDA Toolkit $CUDA_VER : $CUDA_HOME"; CUDA_READY=1; return 0; fi
  command -v nvcc >/dev/null && other="$(nvcc_ver "$(command -v nvcc)")"
  [ -n "$other" ] && say "  CUDA $other détecté ($(command -v nvcc)) : non pris en charge par LAM (12.x ou 11.8). Il reste intact ; un CUDA 12.1 est installé à côté."
  if [ "$CHECK_ONLY" = 1 ]; then
    todo "CUDA Toolkit 12.1 à installer dans vendor/cuda-12.1 (≈ 1 Go à télécharger, sans root)"
    CUDA_VER=12.1; CU=cu121; export CUDA_VER CU
    return 0
  fi
  install_cuda_local
  find_cuda || die "CUDA 12.1 installé mais introuvable : relancez avec --reinstaller"
  ok "CUDA Toolkit $CUDA_VER : $CUDA_HOME"; CUDA_READY=1
}

# verify_cuda : à appeler après ensure_cuda et host_compiler. Compile un petit programme CUDA pour s'en assurer maintenant plutôt qu'au bout d'une
# demi-heure d'installation. Si le CUDA de la machine échoue (en-têtes trop anciens pour la glibc : voir patch_cuda_headers), on passe au CUDA 12.1 de
# vendor/, corrigé, que l'on installe au besoin ; le CUDA du système reste intact.
verify_cuda() {
  [ "${CUDA_READY:-0}" = 1 ] || return 0
  if cuda_compile_test; then ok "essai de compilation CUDA réussi (nvcc $CUDA_VER avec $CXX)"; return 0; fi
  if [ "$CUDA_HOME" = "$VENDOR_CUDA" ]; then
    if [ "$CHECK_ONLY" = 1 ]; then
      printf '%s\n' "$CUDA_TEST_LOG" | sed 's/^/      /' | cut -c1-200
      todo "correctif des en-têtes de vendor/cuda-12.1 à appliquer (nvcc échoue avec la glibc de cette distribution)"
      return 0
    fi
    block "nvcc ne parvient pas à compiler un programme d'essai avec $VENDOR_CUDA et $CXX. Détail : $CUDA_TEST_LOG — supprimez le dossier vendor/cuda-12.1 puis relancez ; sinon copiez ce message dans un ticket."
    return 0
  fi
  say "  Le CUDA $CUDA_VER de $CUDA_HOME ne compile pas (probablement des en-têtes trop anciens pour la glibc de cette distribution) :"
  printf '%s\n' "$CUDA_TEST_LOG" | sed 's/^/      /' | cut -c1-200
  if [ "$CHECK_ONLY" = 1 ]; then
    todo "CUDA 12.1 à installer dans vendor/cuda-12.1 (≈ 1 Go à télécharger, sans root) : celui de la machine ne compile pas"
    return 0
  fi
  [ -f "$VENDOR_CUDA/.ok" ] || install_cuda_local
  use_cuda "$VENDOR_CUDA" || die "CUDA 12.1 de vendor/ inutilisable : supprimez vendor/cuda-12.1 puis relancez"
  host_compiler || die "aucun compilateur compatible avec CUDA $CUDA_VER"
  if cuda_compile_test; then
    ok "CUDA 12.1 de vendor/ utilisé à la place ; essai de compilation réussi"
  else
    block "même le CUDA 12.1 de vendor/ ne compile pas : $CUDA_TEST_LOG"
  fi
}

# ---- compilateur C/C++ -------------------------------------------------------------------------------------------------------------
# nvcc refuse un GCC trop récent : on se rabat sur un gcc-N plus ancien.
gcc_max_for() { case "$1" in 11.8) echo 11 ;; 12.[0-3]) echo 12 ;; 12.[4-7]) echo 13 ;; *) echo 14 ;; esac; }

# host_compiler : exporte CC, CXX (et NVCC_PREPEND_FLAGS si on change de compilateur) ; rend 1 s'il n'y a aucun compilateur assez ancien
host_compiler() {
  local max v gxx
  max="$(gcc_max_for "$CUDA_VER")"
  CC="${CC:-gcc}"; CXX="${CXX:-g++}"
  command -v "$CC" >/dev/null && [ "$("$CC" -dumpversion | cut -d. -f1)" -le "$max" ] && { export CC CXX; return 0; }
  for v in $(seq "$max" -1 9); do
    if command -v "gcc-$v" >/dev/null && command -v "g++-$v" >/dev/null; then
      export CC="gcc-$v" CXX="g++-$v"
      gxx="$(command -v "g++-$v")"
      export NVCC_PREPEND_FLAGS="-ccbin $gxx ${NVCC_PREPEND_FLAGS:-}"
      return 0
    fi
  done
  return 1
}

# ---- Gradio ------------------------------------------------------------------------------------------------------------------------
# ensure_gradio_compat : à appeler dans l'environnement Python de LAM (venv activé). LAM impose Gradio 3.44.3, qui appelle Starlette comme avant la
# version 1.0 ; avec Starlette ≥ 1.0 la page d'accueil répond par une erreur 500 (« TypeError: unhashable type: 'dict' ») et Gradio conclut à tort :
# « When localhost is not accessible, a shareable link must be created ». On garde donc Starlette < 1.0. Sans effet si c'est déjà le cas.
ensure_gradio_compat() {
  if python -c 'import sys; from importlib.metadata import version, PackageNotFoundError
try: sys.exit(0 if int(version("starlette").split(".")[0]) < 1 else 1)
except PackageNotFoundError: sys.exit(0)'; then
    return 0
  fi
  say "  → Starlette 1.x est trop récent pour Gradio 3.44.3 : installation d'une version antérieure à 1.0"
  pip install -q "starlette<1.0" || die "impossible d'installer starlette<1.0 (réseau ?) ; sans lui l'interface ne démarre pas (erreur « localhost is not accessible »)"
}

# ---- FBX SDK -----------------------------------------------------------------------------------------------------------------------
# Le module « fbx » d'Autodesk, qui sert à l'export de l'avatar, a besoin de libxml2.so.2. Des distributions récentes ne fournissent
# plus que libxml2.so.16 : on met alors libxml2 2.13 dans vendor/libxml2 (conda-forge, sans root), et talk/make_avatar.py la charge
# avant le module.
VENDOR_LIBXML2="$VENDOR/libxml2"

# ensure_fbx : à appeler dans l'environnement Python de LAM (venv activé) ; arrête si le FBX SDK ne peut pas se charger
ensure_fbx() {
  local log library="$VENDOR_LIBXML2/lib/libxml2.so.2"
  log="$(python -c 'import fbx' 2>&1)" && return 0
  if [[ "$log" == *libxml2.so.2* ]]; then
    if [ ! -f "$library" ]; then
      say "  → le FBX SDK demande libxml2.so.2, absente de ce système : on en met une copie dans $VENDOR_LIBXML2"
      ensure_micromamba
      "$VENDOR/micromamba" create -y --no-rc -p "$VENDOR_LIBXML2" -c conda-forge 'libxml2=2.13' \
        || { rm -rf "$VENDOR_LIBXML2"; die "installation de libxml2 impossible (réseau ? espace disque ?)"; }
    fi
    log="$(python -c 'import ctypes, sys; ctypes.CDLL(sys.argv[1], mode=ctypes.RTLD_GLOBAL); import fbx' "$library" 2>&1)" \
      && return 0
  fi
  printf '%s\n' "$log" >&2
  die "le FBX SDK ne se charge pas : $(tail -n 1 <<<"$log")"
}
