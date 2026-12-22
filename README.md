# faceto3d

Prototype de test : une photo de visage → un avatar 3D photoréaliste animé,
avec [LAM](https://github.com/aigc3d/LAM).

> Scripts non encore testés sur un GPU.

## Prérequis

- GPU NVIDIA (visé : architecture Ada, 12 Go ; besoin mémoire non publié par LAM)
- Linux, ou Windows avec WSL2 (Ubuntu)
- CUDA Toolkit 12.x (ou 11.8), `nvcc` dans le PATH
- `git`, `wget`, `build-essential`, [`uv`](https://docs.astral.sh/uv/)
- Plusieurs Go d'espace disque

### Exemple sous Ubuntu

Paquets système (les bibliothèques `lib*` servent à Blender) :

```bash
sudo apt install git wget build-essential gcc-12 g++-12 libgl1 libxi6 libxrender1 libxkbcommon0 libsm6 libxxf86vm1 libxfixes3
```

`uv` :

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
```

CUDA Toolkit 12.1, sans toucher au pilote déjà installé :

```bash
wget https://developer.download.nvidia.com/compute/cuda/12.1.0/local_installers/cuda_12.1.0_530.30.02_linux.run
```

```bash
sudo sh cuda_12.1.0_530.30.02_linux.run --silent --toolkit
```

```bash
export PATH=/usr/local/cuda-12.1/bin:$PATH CUDA_HOME=/usr/local/cuda-12.1
```

## Installation et lancement

```bash
WITH_EXPORT=1 bash scripts/setup_lam.sh
```

```bash
bash scripts/run_demo.sh
```

Ouvrez l'adresse affichée (en général http://127.0.0.1:7860).

## Utilisation

1. Déposez une photo : de face, nette, lumière uniforme, sans lunettes.
2. Choisissez un mouvement parmi les vidéos d'exemple.
3. Générez : le résultat est une vidéo de l'avatar animé.
4. Avec `WITH_EXPORT=1`, cochez « Export ZIP file for Chatting Avatar » pour
   obtenir l'avatar animable (`offset.ply`, `skin.glb`, `animation.glb`),
   dans `vendor/LAM/output/open_avatar_chat/`.

L'avatar est fait de *Gaussian splats* : le ZIP est prévu pour
[OpenAvatarChat](https://github.com/HumanAIGC-Engineering/OpenAvatarChat),
ce n'est pas un maillage classique à importer directement dans Unity ou Unreal.

## Licences et données

- Code de LAM : Apache-2.0. **Poids : CC BY-NC 4.0, usage non commercial.**
- Dépendances (dont le modèle de visage FLAME) : licences non vérifiées.
- `WITH_EXPORT=1` télécharge des fichiers depuis le stockage des auteurs de LAM
  (aliyuncs.com) et Blender depuis blender.org.
- N'utilisez que des photos de personnes consentantes.

## Avatar parlant (pas encore scripté)

Piste retenue : [OpenAvatarChat](https://github.com/HumanAIGC-Engineering/OpenAvatarChat)
(`config/chat_with_lam.yaml`), qui anime le ZIP exporté par LAM à partir de l'audio
avec [LAM_Audio2Expression](https://github.com/aigc3d/LAM_Audio2Expression).

Points à régler, relevés dans le code et non testés :

- Par défaut, le modèle de langage et la voix passent par le service cloud
  DashScope (Alibaba) et demandent une clé API.
- Pour le français : modèle local via Ollama, voix Edge TTS (service en ligne de
  Microsoft). Le filtre de texte du module Edge TTS semble supprimer les accents.
- La reconnaissance vocale par défaut (SenseVoiceSmall) ne couvre
  probablement pas le français.
- Les certificats HTTPS et l'avatar par défaut ne sont pas fournis par le dépôt.
