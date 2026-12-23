"""Expressions du visage déduites du texte lu, ajoutées à la synchronisation des lèvres.

Règles simples (mots et ponctuation), sur les 52 coefficients ARKit à 30 images/s.
"""
import re

import numpy as np

BROW_DOWN = (0, 1)
BROW_INNER_UP = 2
BROW_OUTER_UP = (3, 4)
CHEEK_SQUINT = (6, 7)
EYE_WIDE = (20, 21)
MOUTH_FROWN = (29, 30)
MOUTH_SMILE = (43, 44)

MOODS = {
    "neutre": {},
    "joie": {MOUTH_SMILE: 0.45, CHEEK_SQUINT: 0.25, BROW_OUTER_UP: 0.15},
    "tristesse": {BROW_INNER_UP: 0.55, MOUTH_FROWN: 0.35},
    "question": {BROW_INNER_UP: 0.35, BROW_OUTER_UP: 0.40},
    "serieux": {BROW_DOWN: 0.40},
    "surprise": {EYE_WIDE: 0.30, BROW_INNER_UP: 0.40, BROW_OUTER_UP: 0.45},
}

# L'ordre compte : la première règle qui correspond gagne.
RULES = [
    ("tristesse", r"désolée?|malheureusement|tristes?|tristesse|regrett?\w*|hélas|dommage|pardon|décès|perdue?s?"),
    ("serieux", r"attention|danger\w*|important\w*|jamais|interdit\w*|obligatoire|urgent\w*|prudence|grave"),
    ("surprise", r"incroyable|vraiment \?|quoi \?|wow|ça alors|étonnante?"),
    ("joie", r"merci|bravo|félicitations|ravie?|heureux|heureuse|content\w*|joie|super|génial\w*|excellent\w*|"
             r"bienvenue|bonjour|bonsoir|plaisir|adore|magnifique"),
]


def mood_of(sentence: str) -> str:
    text = (sentence or "").lower()
    for mood, words in RULES:
        if re.search(rf"(?<!\w)(?:{words})(?!\w)", text):
            return mood
    if "?" in text:
        return "question"
    if "!" in text:
        return "joie"
    return "neutre"


def target(mood: str) -> np.ndarray:
    values = np.zeros(52, dtype=np.float32)
    for channels, value in MOODS[mood].items():
        values[list(channels) if isinstance(channels, tuple) else channels] = value
    return values


def apply(frames: np.ndarray, audio: np.ndarray, mood: str, current: np.ndarray,
          intensity: float = 1.0, ending: bool = False):
    """Renvoie (images modifiées, expression courante à repasser à l'appel suivant)."""
    out = np.array(frames, dtype=np.float32, copy=True)
    n = len(out)
    if n == 0:
        return out, current
    goal = target(mood) * intensity
    # Volume par image : les sourcils accompagnent les syllabes accentuées.
    loud = np.array([np.sqrt(np.mean(np.square(c))) if len(c) else 0.0
                     for c in np.array_split(np.asarray(audio, dtype=np.float32), n)])
    accent = np.clip((loud - np.median(loud)) / (loud.max() + 1e-6), 0, 1)
    accent = np.convolve(np.pad(accent, 4, mode="edge"), np.ones(9) / 9, mode="valid")

    current = current.copy()
    for i in range(n):
        # Après la dernière parole, le silence ramène le visage au neutre.
        aim = 0 if ending and loud[i] < 1e-3 else goal
        current += (aim - current) * 0.15  # transition d'environ un tiers de seconde
        added = current.copy()
        added[[BROW_INNER_UP, *BROW_OUTER_UP]] += 0.35 * accent[i] * intensity
        out[i] = np.clip(out[i] + added, 0, 1)
    return out, current
