#!/usr/bin/env bash
# Point d'entrée unique : vérifie la machine, installe ce qui manque, puis ouvre la page où taper un texte que l'avatar lit.
#   bash scripts/lancer.sh ma_photo.jpg   avatar créé à partir de cette photo seule (sans vidéo)
#   bash scripts/lancer.sh                dernier visage choisi, sinon un exemple (ou donnez un ZIP d'avatar)
#   bash scripts/lancer.sh --verifier     seulement vérifier et dire ce qui serait installé (rien n'est modifié)
#   bash scripts/lancer.sh --installer    installer sans rien lancer
#   bash scripts/lancer.sh --reinstaller  refaire l'installation de LAM même si elle est déjà faite
# Variables : WITH_EXPORT=0 pour se passer de l'export de l'avatar animable (ni Blender ni FBX SDK) ; CUDA_HOME pour imposer un CUDA Toolkit.
set -euo pipefail

. "$(dirname "$0")/lib.sh"

REINSTALL=0
INSTALL_ONLY=0
AVATAR=""
for a in "$@"; do
  case "$a" in
    --verifier) CHECK_ONLY=1 ;;
    --installer) INSTALL_ONLY=1 ;;
    --reinstaller) REINSTALL=1 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    -*) die "option inconnue : $a (voir : bash scripts/lancer.sh --help)" ;;
    *) [ -z "$AVATAR" ] || die "donnez une seule photo (ou un seul ZIP d'avatar)"
       AVATAR="$a" ;;
  esac
done
export CHECK_ONLY
WITH_EXPORT="${WITH_EXPORT:-1}"
# Vérifié avant l'installation, qui est longue.
if [ -n "$AVATAR" ]; then
  [ -f "$AVATAR" ] || die "fichier introuvable : $AVATAR"
  case "${AVATAR,,}" in
    *.zip) ;;
    *.jpg|*.jpeg|*.png|*.webp) WITH_EXPORT=1 ;;            # créer un avatar demande l'export
    *) die "donnez une photo (.jpg, .png, .webp) ou un avatar (.zip), pas : $AVATAR" ;;
  esac
fi
export WITH_EXPORT
LAM="$VENDOR/LAM"
step() { printf '\n[%s] %s\n' "$1" "$2"; }

[ "$CHECK_ONLY" = 1 ] && say "Mode vérification : rien n'est installé ni lancé."

# ---- 1. système ------------------------------------------------------------------------------------------------------------------
step 1/6 "Système"
if [ "$(uname -s)" != Linux ]; then
  block "Linux (ou WSL2 sous Windows) est nécessaire ; ici : $(uname -s)"
else
  ok "Linux $(uname -m)$(grep -qi microsoft /proc/version 2>/dev/null && printf ' (WSL2)')"
fi

# ---- 2. GPU ------------------------------------------------------------------------------------------------------------------------
step 2/6 "GPU NVIDIA"
export PATH="$PATH:/usr/lib/wsl/lib"                    # nvidia-smi sous WSL2
if ! command -v nvidia-smi >/dev/null; then
  block "nvidia-smi introuvable : le pilote NVIDIA n'est pas installé (Ubuntu : sudo ubuntu-drivers install, puis redémarrer ; WSL2 : pilote Windows)"
else
  info="$(nvidia-smi --query-gpu=name,memory.total,driver_version,compute_cap --format=csv,noheader,nounits 2>/dev/null | head -1 || true)"
  if [ -z "$info" ]; then
    info="$(nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader,nounits 2>/dev/null | head -1 || true)"
  fi
  if [ -z "$info" ]; then
    block "nvidia-smi ne voit aucun GPU : pilote non chargé ou GPU absent (redémarrez, ou vérifiez avec : nvidia-smi)"
  else
    IFS=',' read -r gpu mem drv cc <<<"$info"
    gpu="$(echo "$gpu" | xargs)"; mem="$(echo "$mem" | xargs)"; drv="$(echo "$drv" | xargs)"; cc="$(echo "${cc:-}" | xargs)"
    ok "$gpu, $(( (mem + 512) / 1024 )) Go de mémoire, pilote $drv${cc:+, capacité de calcul $cc}"
    if [ "${drv%%.*}" -lt 525 ] 2>/dev/null; then
      block "pilote NVIDIA $drv trop ancien : les roues PyTorch pour CUDA 12.1 demandent un pilote 525 ou plus (Ubuntu : sudo ubuntu-drivers install)"
    fi
    [ "$mem" -lt 11500 ] 2>/dev/null && warn "moins de 12 Go de mémoire GPU : LAM risque de manquer de mémoire (visé : 12 Go)"
    if [ -n "$cc" ] && [ "${cc%%.*}" -ge 10 ] 2>/dev/null; then
      warn "GPU de génération Blackwell ou plus récente (capacité $cc) : LAM impose PyTorch 2.3 et CUDA 12.1, qui ne les connaissent pas ; l'installation peut aboutir sans que le GPU soit utilisable (erreur « no kernel image is available »)"
    fi
  fi
fi

# ---- 3. paquets système ----------------------------------------------------------------------------------------------------------
step 3/6 "Paquets système"
PKGS=(git wget curl xz-utils build-essential)
[ "$WITH_EXPORT" = 1 ] && PKGS+=(libgl1 libxi6 libxrender1 libxkbcommon0 libsm6 libxxf86vm1 libxfixes3)   # bibliothèques de Blender
if have_dpkg; then
  missing="$(pkg_missing "${PKGS[@]}" | tr '\n' ' ' | xargs)"
  if [ -z "$missing" ]; then
    ok "paquets présents : ${PKGS[*]}"
  elif [ "$CHECK_ONLY" = 1 ]; then
    todo "paquets à installer (apt) : $missing"
  else
    apt_install $missing
    ok "paquets installés : $missing"
  fi
else
  miss=""
  for c in git wget curl make g++ xz; do command -v "$c" >/dev/null || miss="$miss $c"; done
  [ -z "$miss" ] && ok "outils présents : git wget curl make g++ xz" || block "outils manquants :$miss (installez-les avec le gestionnaire de paquets de votre distribution)"
  warn "distribution sans apt : les bibliothèques de Blender (libGL, libXi, libSM…) ne sont pas vérifiées"
fi

# ---- 4. uv ---------------------------------------------------------------------------------------------------------------------------
step 4/6 "uv (gestionnaire d'environnements Python)"
export PATH="$HOME/.local/bin:$PATH"
if command -v uv >/dev/null; then
  ok "uv $(uv --version | awk '{print $2}')"
elif [ "$CHECK_ONLY" = 1 ]; then
  todo "uv à installer (script officiel d'Astral, dans ~/.local/bin)"
else
  say "  → installation de uv"
  curl -LsSf https://astral.sh/uv/install.sh | sh || die "installation de uv impossible (réseau ?) : voir https://docs.astral.sh/uv/"
  export PATH="$HOME/.local/bin:$PATH"
  command -v uv >/dev/null || die "uv installé mais introuvable : ouvrez un nouveau terminal et relancez"
  ok "uv $(uv --version | awk '{print $2}')"
fi

# ---- 5. CUDA et compilateur --------------------------------------------------------------------------------------------------
step 5/6 "CUDA Toolkit et compilateur"
ensure_cuda
if host_compiler; then
  ok "compilateur : $CXX ($("$CXX" -dumpversion))"
  verify_cuda
else
  max="$(gcc_max_for "$CUDA_VER")"
  if [ "$CHECK_ONLY" = 1 ]; then
    todo "gcc-$max et g++-$max à installer (apt) : le GCC du système est trop récent pour CUDA $CUDA_VER"
  else
    apt_install "gcc-$max" "g++-$max"
    host_compiler || die "gcc-$max installé mais introuvable"
    ok "compilateur : $CXX"
    verify_cuda
  fi
fi

# ---- 6. LAM -----------------------------------------------------------------------------------------------------------------------
step 6/6 "LAM"
need_setup=1
if [ "$REINSTALL" = 0 ] && [ -f "$LAM/.setup_ok" ]; then
  if [ "$WITH_EXPORT" = 1 ] && ! grep -q 'export=1' "$LAM/.setup_ok"; then
    say "  LAM est installé sans l'export de l'avatar animable : on complète."
  else
    need_setup=0
    ok "LAM déjà installé ($LAM)"
  fi
fi
if [ "$need_setup" = 1 ]; then
  mkdir -p "$VENDOR"
  free_kb="$(df -Pk "$VENDOR" | awk 'NR==2 {print $4}')"
  if [ "$free_kb" -lt $((15 * 1024 * 1024)) ] 2>/dev/null; then
    block "espace disque insuffisant : $((free_kb / 1024 / 1024)) Go libres, il en faut au moins 15 (PyTorch, modèles, CUDA)"
  fi
  if [ "$CHECK_ONLY" = 1 ]; then
    todo "LAM à installer dans vendor/LAM (plusieurs Go à télécharger, compilation : 15 à 40 minutes)"
  fi
fi

if [ "$CHECK_ONLY" = 1 ]; then
  [ -f "$VENDOR/OpenAvatarChat/.installe_lecture" ] || todo "voix et page de lecture à installer dans vendor/OpenAvatarChat"
  echo
  if [ "${#BLOCKED[@]}" -gt 0 ]; then
    say "À régler vous-même avant de lancer :"; printf '  - %s\n' "${BLOCKED[@]}"
    [ "${#PENDING[@]}" -gt 0 ] && { say "Et que le lancement installera :"; printf '  - %s\n' "${PENDING[@]}"; }
    exit 1
  elif [ "${#PENDING[@]}" -gt 0 ]; then
    say "Rien ne bloque. bash scripts/lancer.sh installera :"; printf '  - %s\n' "${PENDING[@]}"
  else
    say "Tout est prêt : bash scripts/lancer.sh ma_photo.jpg ouvre directement la page."
  fi
  exit 0
fi

if [ "$need_setup" = 1 ]; then
  say "  → installation de LAM (longue : plusieurs Go à télécharger, compilation de modules CUDA)"
  WITH_EXPORT="$WITH_EXPORT" bash "$ROOT/scripts/setup_lam.sh"
fi

[ "$INSTALL_ONLY" = 0 ] || exit 0
echo
exec bash "$ROOT/scripts/lecture.sh" ${AVATAR:+"$AVATAR"}
