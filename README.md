# faceto3d

Prototype de test : une photo de visage → un avatar 3D photoréaliste animé,
avec [LAM](https://github.com/aigc3d/LAM).

> Essais : l'installation complète de LAM (CUDA 12.1, PyTorch, modules compilés) a abouti et l'interface démarre. Une incompatibilité
> entre Gradio 3.44.3 et Starlette 1.x empêchait la page de s'afficher (« When localhost is not accessible… ») : le script garde
> maintenant Starlette < 1.0. Il reste à vérifier la génération d'un avatar à partir d'une photo.
>
> Pour faire parler l'avatar, voir [lire un texte](#faire-lire-un-texte-à-lavatar) ou la [conversation](#conversation-en-français-avec-lavatar).
> La page de LAM (port 7860) ne fait que créer l'avatar : elle n'a pas de zone de texte.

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

## Faire lire un texte à l'avatar

L'avatar 3D est affiché et animé **en direct** dans le navigateur : aucune vidéo n'est
fabriquée. Vous tapez ou collez un texte, il le lit en français, phrase par phrase.

```bash
bash scripts/lecture.sh
```

La commande installe tout au premier lancement, avec un avatar d'exemple. Avec le vôtre :

```bash
bash scripts/lecture.sh vendor/LAM/output/open_avatar_chat/VOTRE_AVATAR.zip
```

1. Ouvrez https://localhost:8282 et acceptez l'avertissement de certificat. L'avatar apparaît tout seul,
   sans micro ni caméra. Si la page était déjà ouverte avant une mise à jour, rechargez-la (F5).
2. Écrivez ou collez votre texte dans la zone en bas de la page.
3. Cliquez sur « Faire lire » (ou Ctrl+Entrée). Le bouton reste grisé pendant la lecture.

**Expressions.** Les lèvres suivent le son et les yeux clignent. Le visage réagit aussi au texte,
phrase par phrase, avec des règles simples (mots-clés et ponctuation) : sourire (« merci », « bravo »,
« ! »), tristesse (« désolé », « malheureusement »), sérieux (« attention »), sourcils levés pour une
question, et sur les syllabes accentuées. L'ironie ou le contexte ne sont pas compris. `EXPRESSION=1.5`
renforce, `EXPRESSION=0` désactive. Les règles sont dans `talk/expressions.py`.

Réglages : `VOICE=fr-FR-HenriNeural` (voix d'homme), `RATE=-10%` (débit plus lent).
La voix est produite par Edge TTS, un **service en ligne de Microsoft** qui reçoit le texte.
Il faut un pilote NVIDIA récent ; ni Ollama ni CUDA Toolkit ne sont nécessaires.

**Bouche.** LAM reconstruit le visage à partir d'une photo bouche fermée et remplit l'intérieur de la bouche
de points pâles, qui paraissent blancs quand l'avatar parle. À chaque lancement, `talk/recolor_mouth.py`
en teinte une copie en rose ; votre ZIP n'est pas modifié. C'est une couleur et non une langue articulée :
elle reste immobile.

**Testé sans GPU**, dans Chromium avec un rendu logiciel, la voix et le modèle d'animation étant simulés :
la zone de texte (bouton, Ctrl+Entrée, reprise après une coupure) et la couleur de la bouche sur les quatre
avatars d'exemple. **Non testés :** la vraie voix, le vrai mouvement des lèvres, le délai réel et un avatar
exporté depuis une de vos photos.

## Conversation en français avec l'avatar

[OpenAvatarChat](https://github.com/HumanAIGC-Engineering/OpenAvatarChat) écoute au
micro, répond et anime l'avatar.

| Rôle | Composant | Où |
|---|---|---|
| Écoute (français) | Whisper `small` | en local |
| Réponse | Ollama, `qwen2.5:7b` | en local |
| Voix | Edge TTS, `fr-FR-DeniseNeural` | **service en ligne de Microsoft** |
| Animation du visage | LAM_Audio2Expression | en local |

Le texte des réponses est envoyé à Microsoft pour produire la voix.

### Prérequis en plus (Ubuntu)

```bash
sudo apt install git-lfs curl openssl ffmpeg libopus0
```

```bash
curl -fsSL https://ollama.com/install.sh | sh
```

Il faut aussi `uv` (installé par `lancer.sh`, ou voir sa documentation) et un pilote NVIDIA récent (PyTorch CUDA 12.8).
Le CUDA Toolkit n'est pas nécessaire pour cette partie.

### Installation et lancement

```bash
bash scripts/setup_talk.sh
```

Avec un avatar d'exemple (LAM n'est pas nécessaire) :

```bash
bash scripts/run_talk.sh
```

Avec votre avatar, exporté par la première partie :

```bash
bash scripts/run_talk.sh vendor/LAM/output/open_avatar_chat/VOTRE_AVATAR.zip
```

Ouvrez https://localhost:8282, acceptez l'avertissement de certificat et autorisez le micro.
La bouche est teintée comme en mode lecture.

Réglages possibles : `LLM_MODEL`, `ASR_MODEL` (à passer aux deux scripts) et `VOICE`.
Si la mémoire GPU manque, essayez `LLM_MODEL=qwen2.5:3b`.

### Ce qui a été testé, sans GPU

Chargement des modules, démarrage du serveur, interface web et avatar d'exemple.
**Non testés :** l'installation complète par les scripts, l'animation, la
reconnaissance avec le vrai modèle Whisper, Ollama, Edge TTS et la mémoire
nécessaire. Le modèle d'animation repose sur un encodeur audio anglais : la
synchronisation des lèvres en français reste à juger.
