# faceto3d

Prototype de test : une photo de visage → un avatar 3D photoréaliste qui lit en français le texte que vous
tapez, avec [LAM](https://github.com/aigc3d/LAM). Aucune vidéo n'est demandée ni fabriquée.

> Essais : l'installation complète de LAM (CUDA 12.1, PyTorch, modules compilés) a abouti sur une carte graphique.
> La création d'un avatar à partir d'une photo n'y a **pas encore été menée à bout**. Sans carte graphique ont été
> vérifiés : l'export avec les vrais FBX SDK et Blender, et le reste de la chaîne avec un faux modèle.

## Prérequis

- VRAM : **12 Go** (valeur visée ; LAM ne publie pas de minimum exact).

## Lancer

Une seule commande, avec votre photo :

```bash
bash scripts/lancer.sh ma_photo.jpg
```

Elle vérifie la machine, installe ce qui manque au premier lancement (long : plusieurs Go à télécharger,
15 à 40 minutes de compilation), crée l'avatar à partir de la photo, puis ouvre la page de lecture.

1. Ouvrez https://localhost:8282 et acceptez l'avertissement de certificat.
2. Tapez votre texte dans la zone en bas de la page.
3. Cliquez sur « Faire lire » (ou Ctrl+Entrée).

Dans la page, vous pouvez aussi [changer de visage et de voix](#choisir-le-visage-et-la-voix).
Sans photo, `bash scripts/lancer.sh` reprend le dernier visage choisi, ou un avatar d'exemple la première fois.

Ce qu'elle contrôle ou installe, dans l'ordre :

1. **Système** : Linux ou WSL2.
2. **GPU** : `nvidia-smi` voit un GPU d'au moins 12 Go de VRAM, pilote 525 ou plus (c'est à vous de l'installer, par exemple `sudo ubuntu-drivers install`).
3. **Paquets** (Debian/Ubuntu, via `sudo apt`, mot de passe demandé) : `git`, `wget`, `curl`, `build-essential`, bibliothèques de Blender.
4. **uv** : installé dans `~/.local/bin` s'il manque.
5. **CUDA Toolkit 12.x ou 11.8 et compilateur** : voir ci-dessous.
6. **LAM** : installé dans `vendor/LAM`, avec Blender pour l'export de l'avatar.

L'export utilise le FBX SDK d'Autodesk, qui demande `libxml2.so.2`. Si votre distribution ne l'a plus, une copie est placée
dans `vendor/libxml2` (sans root), à l'installation ou à la première création d'avatar.

Puis la page de lecture est installée (au premier lancement) et ouverte : voir [faire lire un texte](#faire-lire-un-texte-à-lavatar).

`bash scripts/lancer.sh --verifier` fait seulement le contrôle : rien n'est installé ni lancé, et le script dit ce qu'il ferait.
`--installer` installe sans rien lancer ; `--reinstaller` refait l'installation de LAM.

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

## La photo

De face, nette, lumière uniforme, sans lunettes, bouche fermée, avec un seul visage. Formats : JPG, PNG, WebP
(pas HEIC : exportez d'abord la photo en JPG).

La photo se donne au lancement ou depuis la page (« Ajouter une photo… »). L'avatar est créé une seule fois par photo
et gardé dans `vendor/avatars/` : supprimez son ZIP pour le refaire, ou pour le retirer de la liste des visages.
`bash scripts/creer_avatar.sh ma_photo.jpg` le crée sans ouvrir la page.

L'avatar est fait de *Gaussian splats* : le ZIP est prévu pour
[OpenAvatarChat](https://github.com/HumanAIGC-Engineering/OpenAvatarChat),
ce n'est pas un maillage classique à importer directement dans Unity ou Unreal.

La page d'origine de LAM, qui anime l'avatar avec des vidéos d'exemple, ne sert plus à rien ici
(`bash scripts/run_demo.sh` si vous voulez la voir).

## Licences et données

- Code de LAM : Apache-2.0. **Poids : CC BY-NC 4.0, usage non commercial.**
- Dépendances (dont le modèle de visage FLAME) : licences non vérifiées.
- L'installation télécharge des fichiers depuis le stockage des auteurs de LAM (aliyuncs.com)
  et Blender depuis blender.org.
- N'utilisez que des photos de personnes consentantes.

## Faire lire un texte à l'avatar

L'avatar 3D est affiché et animé **en direct** dans le navigateur : aucune vidéo n'est
fabriquée. Vous tapez ou collez un texte, il le lit en français, phrase par phrase.

Une fois la machine installée, `lecture.sh` suffit (il installe la page de lecture au besoin) :

```bash
bash scripts/lecture.sh ma_photo.jpg
```

Il accepte aussi un ZIP d'avatar, ou rien (dernier visage choisi, sinon l'exemple).

1. Ouvrez https://localhost:8282 et acceptez l'avertissement de certificat. L'avatar apparaît tout seul,
   sans micro ni caméra. Si la page était déjà ouverte avant une mise à jour, rechargez-la (F5).
2. Écrivez ou collez votre texte dans la zone en bas de la page.
3. Cliquez sur « Faire lire » (ou Ctrl+Entrée). Le bouton reste grisé pendant la lecture.

### Choisir le visage et la voix

En bas de la page, au-dessus du texte :

- **Visage** : la liste des avatars déjà créés, et l'exemple. En changer recharge la page (le texte est conservé).
- **Ajouter une photo…** : crée l'avatar de la photo (JPG, PNG ou WebP, 25 Mo au plus) puis l'affiche. Comptez
  quelques minutes ; la page compte les secondes et le détail s'affiche dans le terminal. LAM doit être installé
  (`bash scripts/lancer.sh`). La création utilise la carte graphique pendant que le serveur tourne : si la mémoire
  manque, la page le dit ; arrêtez alors le serveur et lancez `bash scripts/lancer.sh ma_photo.jpg`.
- **Voix** : les voix françaises d'Edge TTS (France, Belgique, Canada, Suisse), femmes et hommes. Le changement vaut
  dès la phrase suivante.

Le visage et la voix choisis sont repris au lancement suivant.

**Expressions.** Les lèvres suivent le son et les yeux clignent. Le visage réagit aussi au texte,
phrase par phrase, avec des règles simples (mots-clés et ponctuation) : sourire (« merci », « bravo »,
« ! »), tristesse (« désolé », « malheureusement »), sérieux (« attention »), sourcils levés pour une
question, et sur les syllabes accentuées. L'ironie ou le contexte ne sont pas compris. `EXPRESSION=1.5`
renforce, `EXPRESSION=0` désactive. Les règles sont dans `talk/expressions.py`.

Le léger mouvement de tête vient d'une petite animation toute faite fournie avec LAM (`animation.glb`).
Elle ne touche ni à la bouche ni aux sourcils.

Réglages au lancement : `RATE=-10%` (débit plus lent), `VOICE=fr-FR-HenriNeural` (remplace la voix gardée).
La voix est produite par Edge TTS, un **service en ligne de Microsoft** qui reçoit le texte.
Il faut un pilote NVIDIA récent ; ni Ollama ni CUDA Toolkit ne sont nécessaires.

**Bouche.** LAM reconstruit le visage à partir d'une photo bouche fermée et remplit l'intérieur de la bouche
de points pâles, qui paraissent blancs quand l'avatar parle. À chaque lancement, `talk/recolor_mouth.py`
en teinte une copie en rose ; votre ZIP n'est pas modifié. C'est une couleur et non une langue articulée :
elle reste immobile.

**Testé sans GPU**, dans Chromium avec un rendu logiciel, la voix et les modèles étant simulés : la zone de
texte (bouton, Ctrl+Entrée, reprise après une coupure), la couleur de la bouche sur les quatre avatars
d'exemple, l'enchaînement photo → avatar → page, et dans la page l'envoi d'une photo, le changement de visage et
de voix. **Non testés :** la création d'un avatar avec le vrai modèle LAM (ni sa mémoire à côté du serveur), la
vraie voix et la vraie liste des voix, le vrai mouvement des lèvres et le délai réel.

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

Avec votre avatar, créé plus haut :

```bash
bash scripts/run_talk.sh vendor/avatars/VOTRE_AVATAR.zip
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
