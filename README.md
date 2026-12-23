# faceto3d

Prototype de test : une photo de visage → un avatar 3D photoréaliste animé,
avec [LAM](https://github.com/aigc3d/LAM).

> Essais : l'installation complète de LAM (CUDA 12.1, PyTorch, modules compilés) a abouti et l'interface démarre. Une incompatibilité
> entre Gradio 3.44.3 et Starlette 1.x empêchait la page de s'afficher (« When localhost is not accessible… ») : le script garde
> maintenant Starlette < 1.0. Il reste à vérifier la génération d'un avatar à partir d'une photo.

## Prérequis

- VRAM : **12 Go** (valeur visée ; LAM ne publie pas de minimum exact).

## Lancer

Une seule commande :

```bash
bash scripts/lancer.sh
```

Elle vérifie la machine, installe ce qui manque, installe LAM au premier lancement (longue : plusieurs Go à télécharger,
15 à 40 minutes de compilation), puis lance l'interface. Les lancements suivants démarrent directement.
Ouvrez l'adresse affichée (en général http://127.0.0.1:7860).

Ce qu'elle contrôle ou installe, dans l'ordre :

1. **Système** : Linux ou WSL2.
2. **GPU** : `nvidia-smi` voit un GPU d'au moins 12 Go de VRAM, pilote 525 ou plus (c'est à vous de l'installer, par exemple `sudo ubuntu-drivers install`).
3. **Paquets** (Debian/Ubuntu, via `sudo apt`, mot de passe demandé) : `git`, `wget`, `curl`, `build-essential`, bibliothèques de Blender.
4. **uv** : installé dans `~/.local/bin` s'il manque.
5. **CUDA Toolkit 12.x ou 11.8 et compilateur** : voir ci-dessous.
6. **LAM** : installé dans `vendor/LAM`, puis l'interface est lancée.

`bash scripts/lancer.sh --verifier` fait seulement le contrôle : rien n'est installé ni lancé, et le script dit ce qu'il ferait.
`--reinstaller` refait l'installation de LAM. `WITH_EXPORT=0 bash scripts/lancer.sh` se passe de l'export de l'avatar animable
(ni Blender ni FBX SDK).

### CUDA : rien à installer à la main

Il faut un CUDA Toolkit 12.x (ou 11.8) pour compiler les modules de LAM. Le script prend celui de la machine s'il convient
(`CUDA_HOME`, `nvcc` du PATH, `/usr/local/cuda-12.*`). Sinon, par exemple avec un CUDA 13 installé, il laisse celui-ci
intact et installe un CUDA 12.1 allégé dans `vendor/cuda-12.1` (≈ 1 Go à télécharger, ≈ 1,8 Go sur le disque), sans root, avec
[micromamba](https://mamba.readthedocs.io/) et le canal conda de NVIDIA. Il choisit aussi un `gcc` assez ancien pour `nvcc`
(`gcc-12` avec CUDA 12.1) et l'installe avec apt s'il manque.

Les en-têtes de CUDA 12.1 déclarent `cospi`, `sinpi` et `rsqrt` sans `noexcept`, ce que la glibc 2.41 ou plus (Ubuntu 25.04 et suivantes)
refuse : `nvcc` s'arrête avec « exception specification is incompatible… ». Le script corrige ces six déclarations dans sa propre copie
(`vendor/cuda-12.1`, jamais dans le CUDA du système) et compile un programme d'essai avant de lancer l'installation longue. Si le CUDA de la
machine échoue à cet essai, il bascule de lui-même sur celui de `vendor/`.

N'utilisez pas l'installateur `.run` de NVIDIA à la main : il exige `libxml2.so.2`, absente des distributions récentes.

Tout ce que le script télécharge est dans `vendor/` (ignoré par git) : supprimer ce dossier remet à zéro.

## Utilisation

1. Déposez une photo : de face, nette, lumière uniforme, sans lunettes.
2. Choisissez un mouvement parmi les vidéos d'exemple.
3. Générez : le résultat est une vidéo de l'avatar animé.
4. Sauf avec `WITH_EXPORT=0`, cochez « Export ZIP file for Chatting Avatar » pour
   obtenir l'avatar animable (`offset.ply`, `skin.glb`, `animation.glb`),
   dans `vendor/LAM/output/open_avatar_chat/`.

L'avatar est fait de *Gaussian splats* : le ZIP est prévu pour
[OpenAvatarChat](https://github.com/HumanAIGC-Engineering/OpenAvatarChat),
ce n'est pas un maillage classique à importer directement dans Unity ou Unreal.

## Licences et données

- Code de LAM : Apache-2.0. **Poids : CC BY-NC 4.0, usage non commercial.**
- Dépendances (dont le modèle de visage FLAME) : licences non vérifiées.
- L'export de l'avatar animable (par défaut) télécharge des fichiers depuis le stockage des auteurs de LAM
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
