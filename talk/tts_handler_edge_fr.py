"""Voix française (Edge TTS, service en ligne de Microsoft) pour OpenAvatarChat.

Remplace le module tts/edgetts, qui supprime les accents, coupe les nombres
décimaux et peut ne jamais prononcer la dernière phrase.
"""
import io
import re
from pathlib import Path
from typing import Dict, Optional, cast

import edge_tts
import librosa
import numpy as np
import soundfile
from loguru import logger
from pydantic import BaseModel, Field

from chat_engine.common.handler_base import (HandlerBase, HandlerBaseInfo,
                                             HandlerDataInfo, HandlerDetail)
from chat_engine.contexts.handler_context import HandlerContext
from chat_engine.contexts.session_context import SessionContext
from chat_engine.data_models.chat_data.chat_data_model import ChatData
from chat_engine.data_models.chat_data_type import ChatDataType
from chat_engine.data_models.chat_engine_config_data import (ChatEngineConfigModel,
                                                             HandlerBaseConfigModel)
from chat_engine.data_models.runtime_data.data_bundle import (DataBundle,
                                                              DataBundleDefinition,
                                                              DataBundleEntry)

# Fin de phrase : ponctuation suivie d'autre chose qu'un chiffre (« 3,5 » reste entier).
SENTENCE_END = re.compile(r"(?<=[.!?…;])(?!\d)|(?<=,)(?!\d)")
# Ne pas prononcer les balises, la mise en forme et les émojis.
UNSPOKEN = re.compile(r"<\|.*?\|>|[*_#`|~\U0001F000-\U0001FAFF\u2600-\u27BF\uFE0F]")


class EdgeFRConfig(HandlerBaseConfigModel, BaseModel):
    voice: str = Field(default="fr-FR-DeniseNeural")
    voice_file: str = Field(default="")  # voix choisie dans la page, relue à chaque phrase
    rate: str = Field(default="+0%")
    sample_rate: int = Field(default=24000)


class EdgeFRContext(HandlerContext):
    def __init__(self, session_id: str):
        super().__init__(session_id)
        self.pending = ""


class HandlerEdgeFR(HandlerBase):
    def __init__(self):
        super().__init__()
        self.config = EdgeFRConfig()

    def get_handler_info(self) -> HandlerBaseInfo:
        return HandlerBaseInfo(config_model=EdgeFRConfig)

    def load(self, engine_config: ChatEngineConfigModel,
             handler_config: Optional[BaseModel] = None):
        if isinstance(handler_config, EdgeFRConfig):
            self.config = handler_config
        # librosa charge ses dépendances au premier appel (plusieurs secondes) : le faire ici.
        librosa.resample(np.zeros(2400, dtype=np.float32), orig_sr=24000, target_sr=16000)
        silence = io.BytesIO()
        soundfile.write(silence, np.zeros(2400), 24000, format="WAV")
        silence.seek(0)
        librosa.load(silence, sr=self.config.sample_rate)

    def create_context(self, session_context: SessionContext, handler_config=None):
        return EdgeFRContext(session_context.session_info.session_id)

    def start_context(self, session_context, handler_context):
        pass

    def get_handler_detail(self, session_context: SessionContext,
                           context: HandlerContext) -> HandlerDetail:
        definition = DataBundleDefinition()
        definition.add_entry(DataBundleEntry.create_audio_entry(
            "avatar_audio", 1, self.config.sample_rate))
        return HandlerDetail(
            inputs={ChatDataType.AVATAR_TEXT: HandlerDataInfo(type=ChatDataType.AVATAR_TEXT)},
            outputs={ChatDataType.AVATAR_AUDIO: HandlerDataInfo(
                type=ChatDataType.AVATAR_AUDIO, definition=definition)},
        )

    def current_voice(self) -> str:
        chosen = Path(self.config.voice_file) if self.config.voice_file else None
        name = chosen.read_text(encoding="utf-8").strip() if chosen and chosen.is_file() else ""
        return name or self.config.voice

    def synthesize(self, sentence: str) -> Optional[np.ndarray]:
        sentence = sentence.strip()
        if not any(c.isalnum() for c in sentence):
            return None
        try:
            data = b"".join(
                chunk["data"] for chunk in edge_tts.Communicate(
                    sentence, self.current_voice(), rate=self.config.rate).stream_sync()
                if chunk["type"] == "audio")
            audio = librosa.load(io.BytesIO(data), sr=self.config.sample_rate)[0]
        except Exception as e:
            logger.error(f"Edge TTS a échoué ({e}) sur : {sentence}")
            return None
        return audio[np.newaxis, ...]

    def handle(self, context: HandlerContext, inputs: ChatData,
               output_definitions: Dict[ChatDataType, HandlerDataInfo]):
        if inputs.type != ChatDataType.AVATAR_TEXT:
            return
        context = cast(EdgeFRContext, context)
        definition = output_definitions[ChatDataType.AVATAR_AUDIO].definition
        context.pending += UNSPOKEN.sub("", inputs.data.get_main_data() or "")
        # Le module LLM ne pose pas « avatar_text_end » : la fin du flux compte aussi.
        end = inputs.is_last_data or inputs.data.get_meta("avatar_text_end", False)

        sentences = SENTENCE_END.split(context.pending)
        context.pending = "" if end else sentences.pop()
        for sentence in sentences:
            audio = self.synthesize(sentence)
            if audio is not None:
                output = DataBundle(definition)
                output.set_main_data(audio)
                # Le texte accompagne le son : il sert à choisir l'expression.
                output.add_meta("avatar_speech_text", sentence.strip())
                context.submit_data(output)
        if end:
            output = DataBundle(definition)
            # Une seconde de silence : le temps de revenir au visage neutre.
            output.set_main_data(np.zeros((1, self.config.sample_rate), dtype=np.float32))
            context.submit_data(output, finish_stream=True)

    def destroy_context(self, context: HandlerContext):
        pass
