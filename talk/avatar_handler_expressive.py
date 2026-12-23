"""LAM_Audio2Expression (lèvres, clignements) + expressions déduites du texte."""
import numpy as np
from pydantic import Field

from . import avatar_handler_lam_audio2expression as lam
from . import expressions


class ExpressiveConfig(lam.AvatarLAMConfig):
    intensity: float = Field(default=1.0)


class HandlerAvatarExpressive(lam.HandlerAvatarLAM):
    def __init__(self):
        super().__init__()
        self.intensity = 1.0
        self.mood = "neutre"
        self.ending = False
        self.current = np.zeros(52, dtype=np.float32)

    def get_handler_info(self):
        return lam.HandlerBaseInfo(config_model=ExpressiveConfig)

    def load(self, engine_config, handler_config=None):
        super().load(engine_config, handler_config)
        self.intensity = getattr(handler_config, "intensity", 1.0)
        raw = self.infer.infer_streaming_audio

        def expressive(audio, ssr, context):
            result, context = raw(audio=audio, ssr=ssr, context=context)
            frames = result.get("expression")
            if frames is not None:
                result["expression"], self.current = expressions.apply(
                    frames, audio, self.mood, self.current, self.intensity,
                    ending=self.ending)
            return result, context

        self.infer.infer_streaming_audio = expressive

    def create_context(self, session_context, handler_config=None):
        self.current = np.zeros(52, dtype=np.float32)
        return super().create_context(session_context, handler_config)

    def handle(self, context, inputs, output_definitions):
        # Le dernier bloc (un court silence) garde l'humeur de la phrase précédente.
        text = inputs.data.get_meta("avatar_speech_text")
        if text:
            self.mood = expressions.mood_of(text)
        self.ending = inputs.is_last_data
        super().handle(context, inputs, output_definitions)
        if self.ending:
            self.mood = "neutre"
